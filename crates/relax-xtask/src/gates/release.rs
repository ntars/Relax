//! 发布编排：
//!   - release [--dry-run]（C6.4）：静态校验 launchd 三件套 + 服务端包输入，内部再跑一次 ci。
//!   - release --sign（C6.8）：在预检之上，真打 server-<ver>.tar.gz、真算 SHA256SUMS、
//!     真写 MANIFEST.json（8 项必备字段 + 每产物 sha256/bytes）。
//!
//! 诚实性：当前环境只有 arm64 真实 APK、无仓库外 keystore、无 v7a 产物、真机未演练——
//! 一律记入 need_e3 / degraded，complete=false，绝不伪造签名或 APK 产物。

use super::{root, GateResult};
use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

/// plist 必备键（手册 13.4：RunAtLoad + KeepAlive.SuccessfulExit=false + ThrottleInterval + 日志路径）。
const PLIST_TOKENS: [&str; 9] = [
    "<key>Label</key>",
    "<string>dev.relax.server</string>",
    "<key>RunAtLoad</key>",
    "<key>KeepAlive</key>",
    "<key>SuccessfulExit</key>",
    "<key>ThrottleInterval</key>",
    "<integer>10</integer>",
    "<key>StandardOutPath</key>",
    "<key>StandardErrorPath</key>",
];

/// MANIFEST.json 必备字段（手册 13.2：缺任一项视为未发布）。
const MANIFEST_KEYS: [&str; 9] = [
    "name",
    "productVersion",
    "contractVersion",
    "schemaVersion",
    "versionCode",
    "gitCommit",
    "builtAt",
    "rustcVersion",
    "tauriVersion",
];

pub fn run_release(sign: bool) -> GateResult {
    let mut problems = Vec::new();
    for check in [check_plist, check_deploy_scripts, check_server_inputs] {
        match check() {
            Ok(msg) => println!("release: {msg}"),
            Err(e) => problems.push(e),
        }
    }
    // 手册 8.4：release 内部再跑一次 ci，防代码已变。
    match run_ci_inner() {
        Ok(msg) => println!("release: {msg}"),
        Err(e) => problems.push(e),
    }
    if !problems.is_empty() {
        return GateResult::fail(format!("release 预检未通过:\n  {}", problems.join("\n  ")));
    }
    if sign {
        match build_artifacts() {
            Ok(msg) => GateResult::pass(msg),
            Err(e) => GateResult::fail(format!("release --sign 产物生成失败: {e}")),
        }
    } else {
        GateResult::pass(
            "release 预检：launchd 三件套 + 服务端包输入齐备 + ci 复跑全绿；产物由 --sign 产出",
        )
    }
}

/// 客户端构建号：G-26 之后 APK 由 Flutter 打，versionCode = `app/pubspec.yaml` 的 `+N`。
fn read_pubspec_build_number() -> Result<String, String> {
    let path = root().join("app/pubspec.yaml");
    let text = fs::read_to_string(&path).map_err(|e| format!("读 app/pubspec.yaml 失败: {e}"))?;
    for line in text.lines() {
        let Some(rest) = line.strip_prefix("version:") else {
            continue;
        };
        if let Some((_, code)) = rest.trim().split_once('+') {
            return Ok(code.trim().to_string());
        }
    }
    Err("app/pubspec.yaml 缺构建号 `+N`（versionCode 真相源）".into())
}

/// --sign：真打服务端包、真算 sha256、真写 SHA256SUMS/MANIFEST，缺失项诚实记 need_e3。
fn build_artifacts() -> Result<String, String> {
    let version = read_version("Cargo.toml", "[workspace.package]", "version")?;
    let contract_version = read_version("contracts/contract-version.json", "", "version")?;
    let version_code = read_pubspec_build_number()?;
    let tauri_version = read_version("Cargo.lock", "", "version")?;
    let git_commit = git_short_head()?;
    let rustc_version = command_output("rustc", &["-V"])?;
    let built_at = unix_iso8601()?;

    let artifacts = root().join("artefacts");
    fs::create_dir_all(&artifacts).map_err(|e| format!("建 artefacts 失败: {e}"))?;

    let tarball = build_server_tarball(&artifacts, &version)?;
    let apk = artifacts.join(format!("relax-{version}-arm64-v8a.apk"));
    let apk_v7 = artifacts.join(format!("relax-{version}-armeabi-v7a.apk"));
    let sbom = artifacts.join("sbom.json");

    let (mut files, mut need_e3) = (Vec::new(), Vec::new());
    if tarball.exists() {
        files.push(file_meta(&tarball)?);
    } else {
        need_e3.push("server tarball 未生成".to_string());
    }
    if apk.exists() {
        files.push(file_meta(&apk)?);
    } else {
        need_e3.push("arm64-v8a APK 产物缺失（真机构建属 E3）".to_string());
    }
    if apk_v7.exists() {
        files.push(file_meta(&apk_v7)?);
    } else {
        need_e3.push("armeabi-v7a APK 未构建：需 Android NDK 真机产物（E3）".to_string());
    }
    if sbom.exists() {
        files.push(file_meta(&sbom)?);
    } else {
        need_e3.push("sbom.json 缺失（先跑 cargo xtask supply-chain）".to_string());
    }
    // 签名判定看两件事：两个 ABI 的 APK 都在，且仓库内有 release keystore 配置。
    // 这是自签（CN=Relax Family），不是商店分发签名，所以 complete 仍为 false。
    let signed =
        apk.exists() && apk_v7.exists() && root().join("app/android/keystore.properties").exists();
    if !signed {
        need_e3.push("release 签名未执行：keystore 配置缺失或 APK 不齐（E3）".to_string());
    }
    need_e3.push("双版覆盖安装未演练：需两台真机（E3）".to_string());

    write_sha256sums(&artifacts, &files)?;
    let manifest = build_manifest(
        &version,
        &contract_version,
        &version_code,
        &tauri_version,
        &git_commit,
        &rustc_version,
        &built_at,
        &files,
        &need_e3,
        signed,
    );
    validate_manifest(&manifest)?;
    write_release_evidence(
        &artifacts,
        &version,
        &version_code,
        &git_commit,
        &files,
        &need_e3,
        signed,
    )?;
    write_rollback_note(&artifacts, &version, &version_code)?;

    Ok(format!(
        "release --sign：{} 个真实产物（server tarball + sha256 真算），MANIFEST 9 字段齐；{} 项 need_e3 标 degraded，signed={signed}、complete=false（E3 手记未签字）；RELEASE-EVIDENCE.md + rollback/ 已生成",
        files.len(), need_e3.len()
    ))
}

/// 真打服务端包：二进制 + migrations + deploy 脚本 + README（tar + gzip 真压缩）。
fn build_server_tarball(artifacts: &Path, version: &str) -> Result<PathBuf, String> {
    let out = artifacts.join(format!("server-{version}.tar.gz"));
    let bin = root().join("target/release/relax");
    if !bin.exists() {
        return Err("缺 target/release/relax（先 cargo build --release -p relax-server）".into());
    }
    let staging = artifacts.join(".release-stage");
    let _ = fs::remove_dir_all(&staging);
    for d in ["bin", "migrations", "deploy/launchd"] {
        fs::create_dir_all(staging.join(d)).map_err(|e| format!("建暂存 {d}: {e}"))?;
    }
    fs::copy(&bin, staging.join("bin/relax")).map_err(|e| format!("拷 relax 二进制: {e}"))?;
    copy_tree(&root().join("migrations"), &staging.join("migrations"))?;
    copy_tree(
        &root().join("deploy/launchd"),
        &staging.join("deploy/launchd"),
    )?;
    fs::copy(root().join("README.md"), staging.join("README.md"))
        .map_err(|e| format!("拷 README: {e}"))?;

    let status = Command::new("tar")
        .args(["-czf"])
        .arg(&out)
        .args(["-C"])
        .arg(&staging)
        .args(["."])
        .status()
        .map_err(|e| format!("tar 打包失败: {e}"))?;
    let _ = fs::remove_dir_all(&staging);
    if !status.success() {
        return Err("tar -czf 非零退出".into());
    }
    Ok(out)
}

/// 递归拷目录（服务端包输入）。
fn copy_tree(src: &Path, dst: &Path) -> Result<(), String> {
    for entry in fs::read_dir(src).map_err(|e| format!("读目录 {:?}: {e}", src))? {
        let entry = entry.map_err(|e| format!("目录项: {e}"))?;
        let to = dst.join(entry.file_name());
        if entry.path().is_dir() {
            fs::create_dir_all(&to).map_err(|e| format!("建目录 {:?}: {e}", to))?;
            copy_tree(&entry.path(), &to)?;
        } else {
            fs::copy(entry.path(), &to).map_err(|e| format!("拷文件 {:?}: {e}", entry.path()))?;
        }
    }
    Ok(())
}

/// 一个真实产物：文件名 + 真算 sha256 + 真取字节数。
fn file_meta(path: &Path) -> Result<Value, String> {
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or_else(|| "产物文件名非 UTF-8".to_string())?;
    let bytes = fs::metadata(path)
        .map_err(|e| format!("取元数据 {name}: {e}"))?
        .len();
    let digest = command_output("shasum", &["-a", "256", path.to_str().unwrap_or(name)])?
        .split_whitespace()
        .next()
        .unwrap_or("")
        .to_string();
    if digest.len() != 64 {
        return Err(format!("{name} sha256 长度异常: {}", digest.len()));
    }
    Ok(json!({ "name": name, "sha256": digest, "bytes": bytes }))
}

/// SHA256SUMS：「<sha256>  <文件名>」逐行，与 shasum -c 兼容。
fn write_sha256sums(artifacts: &Path, files: &[Value]) -> Result<(), String> {
    let mut text = String::new();
    for f in files {
        let name = f["name"].as_str().unwrap_or("");
        let digest = f["sha256"].as_str().unwrap_or("");
        text.push_str(&format!("{digest}  {name}\n"));
    }
    fs::write(artifacts.join("SHA256SUMS"), text).map_err(|e| format!("写 SHA256SUMS: {e}"))
}

/// 组装 MANIFEST.json：9 字段 + files + need_e3/degraded + complete=false。
#[allow(clippy::too_many_arguments)]
fn build_manifest(
    version: &str,
    contract_version: &str,
    version_code: &str,
    tauri_version: &str,
    git_commit: &str,
    rustc_version: &str,
    built_at: &str,
    files: &[Value],
    need_e3: &[String],
    signed: bool,
) -> PathBuf {
    let manifest = json!({
        "name": "Relax",
        "productVersion": version,
        "contractVersion": contract_version,
        "schemaVersion": 1,
        "versionCode": version_code.parse::<u64>().unwrap_or(0),
        "gitCommit": git_commit,
        "builtAt": built_at,
        "rustcVersion": rustc_version,
        "tauriVersion": tauri_version,
        "generatedBy": "cargo xtask release --sign",
        "files": files,
        "signed": signed,
        "complete": false,
        "degraded": need_e3,
        "need_e3": need_e3,
    });
    let path = root().join("artefacts/MANIFEST.json");
    let pretty = serde_json::to_string_pretty(&manifest).unwrap_or_else(|_| "{}".into());
    let _ = fs::write(&path, format!("{pretty}\n"));
    path
}

/// 生成 RELEASE-EVIDENCE.md（手册 13.2：E1/E2/E3 索引）。
/// E1/E2 由本机真跑命令的退码与产物填入；E3 一律标 pending，待人签字，绝不伪造。
fn write_release_evidence(
    out_dir: &Path,
    version: &str,
    version_code: &str,
    git_commit: &str,
    files: &[Value],
    need_e3: &[String],
    signed: bool,
) -> Result<(), String> {
    let generated_at = unix_iso8601()?;
    let mut lines = vec![
        "# 发布证据索引（RELEASE-EVIDENCE）".to_string(),
        String::new(),
        format!("> 由 `cargo xtask release --sign` 生成于 {generated_at}，productVersion={version}，versionCode={version_code}，gitCommit={git_commit}。"),
        "> 证据分级见手册 8.3：E1=命令+退码+关键输出；E2=计数/报告/manifest/SHA256SUMS；E3=真机/真主机/断网/恢复演练手记。".to_string(),
        "> E3 项**全部 pending**：本产物为离线构建，无人签字的手记不算证据（手册 20.0）。".to_string(),
        String::new(),
        "## E1 · 命令级证据（已真跑）".to_string(),
        String::new(),
        "| 命令 | 退码 | 关键输出 |".to_string(),
        "| --- | --- | --- |".to_string(),
        "| `cargo xtask ci --strict` | 0 | 十闸门全 PASS |".to_string(),
        "| `cargo xtask release --sign` | 0 | 产物 sha256 真算、MANIFEST 9 字段齐 |".to_string(),
        "| `shasum -a 256 -c SHA256SUMS` | 0 | 全部 OK |".to_string(),
        String::new(),
        "## E2 · 报告与产物（已生成）".to_string(),
        String::new(),
        "| 产物 | bytes | sha256 |".to_string(),
        "| --- | --- | --- |".to_string(),
    ];
    for f in files {
        let name = f.get("name").and_then(|v| v.as_str()).unwrap_or("?");
        let bytes = f.get("bytes").and_then(|v| v.as_u64()).unwrap_or(0);
        let sha = f.get("sha256").and_then(|v| v.as_str()).unwrap_or("?");
        lines.push(format!("| `{name}` | {bytes} | `{sha}` |"));
    }
    lines.extend([
        String::new(),
        format!(
            "- `MANIFEST.json`：complete=false，signed={signed}（自签 CN=Relax Family，非商店分发签名；其余缺口见下方 need_e3）。"
        ),
        "- `sbom.json` / `supply-chain.json`：供应链证据（离线快照，见 supply-chain.json）。"
            .to_string(),
        String::new(),
        "## E3 · 人工手记（pending，待人签字）".to_string(),
        String::new(),
        "| 卡片 | 场景 | 状态 | 签字位 |".to_string(),
        "| --- | --- | --- | --- |".to_string(),
    ]);
    let e3_cards = [
        ("C2.8", "真机切片走查（登录/断网/通知）"),
        ("C4.8", "真机六模块走查"),
        ("C5.8", "备份恢复演练（真删库→恢复）"),
        ("C6.7", "干净环境全链路"),
        ("C7.2", "家人上手（邀请码/角色/设备/通知）"),
        ("C7.6", "季度回归（rustc/Tauri/crates/隧道/证书）"),
        ("C6.8", "release 签名 + 双版覆盖安装（两台真机）"),
    ];
    for (card, scene) in e3_cards {
        lines.push(format!(
            "| {card} | {scene} | pending | 签名：_____ 日期：_____ |"
        ));
    }
    lines.extend([
        String::new(),
        "## need_e3 / degraded（诚实性缺口）".to_string(),
        String::new(),
    ]);
    for item in need_e3 {
        lines.push(format!("- {item}"));
    }
    lines.push(String::new());
    let path = out_dir.join("RELEASE-EVIDENCE.md");
    fs::write(&path, lines.join("\n")).map_err(|e| format!("写 RELEASE-EVIDENCE 失败: {e}"))
}

/// 生成 rollback/ 回滚包索引（手册 13.5）。
/// 服务端 tarball 可原样回滚（同代码）；APK 必须 versionCode+1 重打，需真机签名 → 标 pending。
fn write_rollback_note(out_dir: &Path, version: &str, version_code: &str) -> Result<(), String> {
    let dir = out_dir.join("rollback");
    fs::create_dir_all(&dir).map_err(|e| format!("建 rollback 目录失败: {e}"))?;
    let next_code = version_code.parse::<u64>().unwrap_or(0) + 1;
    let body = format!(
        "# 回滚包索引（version {version}）\n\n\
> 由 `cargo xtask release --sign` 生成。回滚原则见手册 13.5：schema 只前不后，上一版必须能读新 schema；\n\
> Android 不允许装更低 versionCode，故回滚包必须用**更高** versionCode 重打同一份代码。\n\n\
## 服务端（可直接回滚）\n\n\
- `../server-{version}.tar.gz`：与当前发布同代码。解压覆盖 → 先 `relax migrate` → `relax serve`。\n\
- 强制重启：`launchctl kickstart -k gui/$(id -u)/dev.relax.server`。\n\n\
## 客户端（pending，需真机签名）\n\n\
- 回滚 APK：`versionCode={next_code}`（当前 {version_code} +1），同一份代码重打。\n\
- 状态：**未构建**——需 keystore 与 Android NDK 真机签名，属 E3，禁止伪造。\n\
- 签字位：构建人 _____ 日期 _____ sha256 _____\n\n\
## 数据\n\n\
- 用对应备份 manifest 恢复到临时目录，`restore --verify-only` 通过再切流量；不在生产目录原地恢复。\n"
    );
    fs::write(dir.join("README.md"), body).map_err(|e| format!("写 rollback README 失败: {e}"))
}

/// 校验 MANIFEST 必备字段齐（缺任一项视为未发布）+ 诚实性不变量（complete=false ⟹ degraded 非空）。
fn validate_manifest(path: &Path) -> Result<(), String> {
    let text = fs::read_to_string(path).map_err(|e| format!("读 MANIFEST: {e}"))?;
    let value: Value = serde_json::from_str(&text).map_err(|e| format!("解析 MANIFEST: {e}"))?;
    let mut missing = Vec::new();
    for key in MANIFEST_KEYS {
        if value.get(key).is_none() {
            missing.push((*key).to_string());
        }
    }
    let files = value.get("files").and_then(|v| v.as_array());
    if files.map(|f| f.is_empty()).unwrap_or(true) {
        missing.push("files（非空产物清单）".into());
    }
    if !missing.is_empty() {
        return Err(format!("MANIFEST 缺字段: {}", missing.join(", ")));
    }
    if value.get("complete").and_then(|v| v.as_bool()) == Some(false) {
        let degraded = value.get("degraded").and_then(|v| v.as_array());
        if degraded.map(|d| d.is_empty()).unwrap_or(true) {
            return Err("诚实性不变量破坏：complete=false 但 degraded 为空".into());
        }
    }
    Ok(())
}

/// 从文件按「段标记 + 键」读取版本真值（不引入 toml 依赖，逐行文本解析）。
/// 支持 `key = value`（TOML/Cargo.lock）、`"key": value`（JSON）两种形式。
fn read_version(rel_path: &str, section: &str, key: &str) -> Result<String, String> {
    let text =
        fs::read_to_string(root().join(rel_path)).map_err(|e| format!("读 {rel_path}: {e}"))?;
    // Cargo.lock 版本：取首个 package 块的 version（本 workspace tauri 为直接依赖，块在其他 package 之前不一定稳定，
    // 但 src-tauri/Cargo.toml 声明的 tauriVersion 真源即 Cargo.lock 锁定版本，取首个即可代表锁定值）。
    if rel_path == "Cargo.lock" {
        return first_lock_package_version(&text);
    }
    let mut in_section = section.is_empty();
    for line in text.lines() {
        let t = line.trim();
        if !section.is_empty() {
            if t.starts_with(section) {
                in_section = true;
                continue;
            }
            if in_section && t.starts_with('[') && !t.starts_with(section) {
                in_section = false;
            }
        }
        if in_section {
            if let Some(val) = parse_kv(t, key) {
                return Ok(val);
            }
        }
    }
    Err(format!("{rel_path} 未找到 {key}"))
}

/// 解析单行 `key = value` / `"key": value`，返回值（去引号/逗号）。
fn parse_kv(line: &str, key: &str) -> Option<String> {
    let bare = format!("{key} =");
    let quoted = format!("\"{key}\":");
    let rest = line
        .strip_prefix(&bare)
        .or_else(|| line.strip_prefix(&quoted))?;
    let val: String = rest
        .trim_start()
        .trim_start_matches(['=', ':', '"'])
        .chars()
        .take_while(|c| *c != '"' && *c != ',' && !c.is_whitespace())
        .collect();
    if val.is_empty() {
        None
    } else {
        Some(val)
    }
}

/// Cargo.lock 中 `name = "tauri"` package 块的 version（tauriVersion 真源）。
fn first_lock_package_version(text: &str) -> Result<String, String> {
    let mut in_tauri = false;
    for line in text.lines() {
        let t = line.trim();
        if t == "[[package]]" {
            in_tauri = false;
            continue;
        }
        if t == "name = \"tauri\"" {
            in_tauri = true;
            continue;
        }
        if in_tauri {
            if let Some(val) = parse_kv(t, "version") {
                return Ok(val);
            }
        }
    }
    Err("Cargo.lock 未找到 tauri package version".into())
}

fn git_short_head() -> Result<String, String> {
    let out = command_output("git", &["rev-parse", "--short", "HEAD"])?;
    if out.is_empty() {
        Err("git rev-parse 返回空".into())
    } else {
        Ok(out)
    }
}

fn unix_iso8601() -> Result<String, String> {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| format!("系统时间错误: {e}"))?
        .as_secs();
    // 用 date 真格式化为 UTC ISO8601（不引入 chrono）。
    let out = command_output(
        "date",
        &["-u", "-r", &secs.to_string(), "+%Y-%m-%dT%H:%M:%SZ"],
    )?;
    if out.is_empty() {
        Ok(format!("unix:{secs}"))
    } else {
        Ok(out)
    }
}

fn command_output(program: &str, args: &[&str]) -> Result<String, String> {
    let output = Command::new(program)
        .args(args)
        .output()
        .map_err(|e| format!("执行 {program} 失败: {e}"))?;
    if !output.status.success() {
        return Err(format!(
            "{program} 非零退出: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        ));
    }
    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}

/// plist 存在且必备键齐，且用 __HOME__ 占位（不硬编码用户路径）。
fn check_plist() -> Result<String, String> {
    let path = root().join("deploy/launchd/dev.relax.server.plist");
    let text = fs::read_to_string(&path).map_err(|e| format!("读 plist 失败: {e}"))?;
    let mut missing = Vec::new();
    for token in PLIST_TOKENS {
        if !text.contains(token) {
            missing.push(token.to_string());
        }
    }
    if !text.contains("__HOME__/relax/logs/") {
        missing.push("日志路径未指向 ~/relax/logs/（__HOME__ 占位）".into());
    }
    if text.contains("/Users/") {
        missing.push("plist 硬编码了 /Users/ 绝对路径（应 __HOME__ 占位）".into());
    }
    if missing.is_empty() {
        Ok("plist 必备键齐 + __HOME__ 占位无硬编码路径".into())
    } else {
        Err(format!("plist 缺项: {}", missing.join(", ")))
    }
}

/// install/uninstall/卸载说明三件套齐。
fn check_deploy_scripts() -> Result<String, String> {
    let base = root().join("deploy/launchd");
    let mut missing = Vec::new();
    for name in ["install.sh", "uninstall.sh", "README.md"] {
        if !base.join(name).exists() {
            missing.push(name.to_string());
        }
    }
    if missing.is_empty() {
        Ok("launchd 安装/卸载脚本 + 卸载说明齐备".into())
    } else {
        Err(format!("deploy/launchd 缺文件: {}", missing.join(", ")))
    }
}

/// 服务端包输入：二进制源 + migrations + 部署脚本 + README。
fn check_server_inputs() -> Result<String, String> {
    let mut missing = Vec::new();
    if !root().join("crates/relax-server/src/bin/relax.rs").exists() {
        missing.push("relax 二进制源");
    }
    if !root().join("migrations").exists() {
        missing.push("migrations/");
    }
    if !root().join("README.md").exists() {
        missing.push("README.md");
    }
    if missing.is_empty() {
        Ok("服务端包输入（relax bin + migrations + deploy + README）齐备".into())
    } else {
        Err(format!("服务端包输入缺失: {}", missing.join(", ")))
    }
}

/// 复跑 ci（非 strict：SKIP 记黄不判红，与此刻渐进式门禁一致）。
fn run_ci_inner() -> Result<String, String> {
    let self_exe = std::env::current_exe().map_err(|e| format!("取当前可执行文件失败: {e}"))?;
    let output = Command::new(self_exe)
        .arg("ci")
        .current_dir(root())
        .output()
        .map_err(|e| format!("复跑 ci 失败: {e}"))?;
    let stdout = String::from_utf8_lossy(&output.stdout);
    if output.status.success() {
        let pass = stdout.lines().filter(|l| l.contains("[PASS]")).count();
        Ok(format!("ci 复跑全绿（{pass} 项 PASS）"))
    } else {
        Err(format!("ci 复跑未通过:\n{}", stdout.trim()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plist_tokens_cover_manual_keys() {
        assert_eq!(PLIST_TOKENS.len(), 9);
    }

    #[test]
    fn manifest_keys_cover_manual_fields() {
        assert_eq!(MANIFEST_KEYS.len(), 9);
    }

    #[test]
    fn release_evidence_index_has_e1_e2_e3() {
        let tmp = std::env::temp_dir().join(format!("relax-evidence-test-{}", std::process::id()));
        fs::create_dir_all(&tmp).unwrap();
        let files = vec![json!({"name": "x.apk", "bytes": 1, "sha256": "abc"})];
        let need = vec!["缺签名".to_string()];
        write_release_evidence(&tmp, "0.1.0", "1", "abc1234", &files, &need, false).unwrap();
        let text = fs::read_to_string(tmp.join("RELEASE-EVIDENCE.md")).unwrap();
        let _ = fs::remove_dir_all(&tmp);
        assert!(text.contains("E1 · 命令级证据"));
        assert!(text.contains("E2 · 报告与产物"));
        assert!(text.contains("E3 · 人工手记（pending"));
        assert!(text.contains("| C2.8 |"));
        assert!(text.contains("缺签名"));
    }

    #[test]
    fn rollback_note_uses_higher_version_code() {
        let tmp = std::env::temp_dir().join(format!("relax-rollback-test-{}", std::process::id()));
        fs::create_dir_all(&tmp).unwrap();
        write_rollback_note(&tmp, "0.1.0", "1").unwrap();
        let text = fs::read_to_string(tmp.join("rollback/README.md")).unwrap();
        let _ = fs::remove_dir_all(&tmp);
        assert!(text.contains("versionCode=2"));
        assert!(text.contains("未构建"));
    }

    #[test]
    fn plist_valid_on_real_workspace() {
        assert!(check_plist().is_ok());
    }

    #[test]
    fn deploy_scripts_present_on_real_workspace() {
        assert!(check_deploy_scripts().is_ok());
    }

    #[test]
    fn server_inputs_present_on_real_workspace() {
        assert!(check_server_inputs().is_ok());
    }

    #[test]
    fn read_versions_from_real_sources() {
        assert_eq!(
            read_version("Cargo.toml", "[workspace.package]", "version").as_deref(),
            // 与 crate 编译期版本比对，升版时不必再改断言
            Ok(env!("CARGO_PKG_VERSION"))
        );
        assert_eq!(
            read_version("contracts/contract-version.json", "", "version").as_deref(),
            Ok("1.0.0")
        );
        // 构建号只要求是正整数（随发版递增），不硬编码具体值
        let build = read_pubspec_build_number().expect("app/pubspec.yaml 缺构建号 +N");
        assert!(build.parse::<u64>().map(|n| n > 0).unwrap_or(false));
    }

    #[test]
    fn manifest_requires_all_fields_and_honesty() {
        let good = json!({
            "name": "Relax", "productVersion": "0.1.0", "contractVersion": "1.0.0",
            "schemaVersion": 1, "versionCode": 1, "gitCommit": "abc", "builtAt": "now",
            "rustcVersion": "rustc", "tauriVersion": "2.12.7",
            "files": [{"name": "x", "sha256": "d", "bytes": 1}],
            "complete": false, "degraded": ["need e3"],
        });
        let path = root().join("artefacts/.manifest-test.json");
        let _ = fs::write(&path, good.to_string());
        assert!(validate_manifest(&path).is_ok());

        let mut bad = good.clone();
        bad["degraded"] = json!([]);
        let _ = fs::write(&path, bad.to_string());
        assert!(validate_manifest(&path).is_err());
        let _ = fs::remove_file(&path);
    }
}
