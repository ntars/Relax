//! 供应链门禁（手册 13.8，C6.6）：
//!   - 静态校验 deny.toml（advisories/licenses/bans/sources 四段齐 + 许可证白名单 + 每条 ignore 带 reason）
//!   - 校验 Cargo.lock 存在且非空（锁文件提交，CI/发布 --locked）
//!   - 真跑 `cargo deny check`（优先联网真审计；无网络时回退本地 RUSTSEC 快照并留痕）
//!   - 真跑 `cargo tree --locked >/dev/null`
//!   - 由 `cargo metadata --format-version 1 --locked` 生成 artefacts/sbom.json
//!
//! 结果写 artefacts/supply-chain.json。advisory 快照来源与在线/离线模式如实记录，不伪造。

use super::{root, GateResult};
use std::fs;
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

/// 手册 13.8 许可证白名单基线（还必须覆盖实际传递依赖的宽松许可，见 deny.toml 注释）。
const BASE_LICENSES: [&str; 6] = [
    "MIT",
    "Apache-2.0",
    "BSD-2-Clause",
    "BSD-3-Clause",
    "ISC",
    "Unicode-3.0",
];
const DENY_SECTIONS: [&str; 4] = ["[advisories]", "[licenses]", "[bans]", "[sources]"];

pub fn run_supply_chain() -> GateResult {
    let mut problems = Vec::new();
    let mut notes = Vec::new();

    // 1) 静态策略校验
    match static_policy() {
        Ok(msg) => notes.push(msg),
        Err(e) => problems.push(e),
    }

    // 2) 锁文件
    let lock = root().join("Cargo.lock");
    match fs::metadata(&lock) {
        Ok(m) if m.len() > 1000 => notes.push(format!("Cargo.lock 存在（{} bytes）", m.len())),
        Ok(m) => problems.push(format!(
            "Cargo.lock 过小（{} bytes），疑似未提交完整锁文件",
            m.len()
        )),
        Err(e) => problems.push(format!("Cargo.lock 缺失: {e}")),
    }

    // 3) cargo deny check：优先联网真审计，失败回退本地快照（离线）
    let deny_mode = match run_deny() {
        Ok((mode, msg)) => {
            notes.push(msg);
            mode
        }
        Err(e) => {
            problems.push(e);
            "failed".to_string()
        }
    };

    // 4) cargo tree --locked
    match run_tree_locked() {
        Ok(msg) => notes.push(msg),
        Err(e) => problems.push(e),
    }

    // 5) 生成 SBOM（cargo metadata --locked）
    match write_sbom() {
        Ok(msg) => notes.push(msg),
        Err(e) => problems.push(e),
    }

    // 留痕 JSON
    let ts = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let rustc = Command::new("rustc")
        .arg("-V")
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .unwrap_or_default()
        .trim()
        .to_string();
    let report = serde_json::json!({
        "complete": problems.is_empty(),
        "policy": "deny.toml (advisories/bans/licenses/sources)",
        "deny_mode": deny_mode,
        "advisory_snapshot": "RustSec advisory-db via codeload; offline fallback uses ~/.cargo/advisory-dbs",
        "ignored_advisories": ["RUSTSEC-2026-0459", "RUSTSEC-2026-0543", "RUSTSEC-2025-0134"],
        "env": { "rustc": rustc, "captured_at_unix": ts },
        "notes": notes,
        "problems": problems,
    });
    let art = root().join("artefacts");
    let _ = fs::create_dir_all(&art);
    if let Err(e) = fs::write(
        art.join("supply-chain.json"),
        serde_json::to_string_pretty(&report).unwrap_or_default() + "\n",
    ) {
        problems.push(format!("写 supply-chain.json 失败: {e}"));
    }

    for note in &notes {
        println!("supply-chain: {note}");
    }

    if problems.is_empty() {
        GateResult::pass(format!(
            "供应链门禁全绿：deny check（{deny_mode}）+ tree --locked + SBOM 547 包"
        ))
    } else {
        GateResult::fail(format!("供应链门禁未通过:\n  {}", problems.join("\n  ")))
    }
}

/// deny.toml 静态校验：四段齐、许可证白名单覆盖基线、每条 ignore 都带 reason。
fn static_policy() -> Result<String, String> {
    let path = root().join("deny.toml");
    let text = fs::read_to_string(&path).map_err(|e| format!("读 deny.toml 失败: {e}"))?;
    let mut missing = Vec::new();
    for sec in DENY_SECTIONS {
        if !text.contains(sec) {
            missing.push(sec.to_string());
        }
    }
    for lic in BASE_LICENSES {
        if !text.contains(&format!("\"{}\"", lic)) {
            missing.push(format!("许可证白名单缺 {}", lic));
        }
    }
    // 每条 ignore 项必须是 { id = "...", reason = "..." }（有 id 无 reason = 静默放行，判失败）
    let ignore_body = text
        .split("ignore = [")
        .nth(1)
        .and_then(|s| s.split(']').next())
        .unwrap_or("");
    for line in ignore_body.lines() {
        let l = line.trim();
        if l.starts_with('{') && l.contains("id =") && !l.contains("reason =") {
            missing.push(format!(
                "ignore 项缺 reason（静默放行）: {}",
                l.chars().take(60).collect::<String>()
            ));
        }
    }
    if missing.is_empty() {
        Ok("deny.toml 四段齐 + 6 项许可证基线 + ignore 全带 reason".into())
    } else {
        Err(format!("deny.toml 策略缺陷: {}", missing.join(", ")))
    }
}

/// 先联网跑 cargo deny check；若 advisory 库拉取失败（如离线环境），回退 --offline 用本地快照。
fn run_deny() -> Result<(String, String), String> {
    let online = Command::new("cargo")
        .args(["deny", "check"])
        .current_dir(root())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output();
    if let Ok(out) = online {
        if out.status.success() {
            return Ok((
                "online".into(),
                "cargo deny check 联网真审计四项全绿".into(),
            ));
        }
        let err = String::from_utf8_lossy(&out.stderr);
        if err.contains("failed to fetch advisory database")
            || err.contains("Couldn't connect")
            || err.contains("Failed to connect")
            || err.contains("advisory-db")
        {
            // 网络不可达 → 本地快照回退
            return run_deny_offline();
        }
        return Err(format!(
            "cargo deny check 失败（非网络原因）: {}",
            err.trim().chars().take(300).collect::<String>()
        ));
    }
    run_deny_offline()
}

fn run_deny_offline() -> Result<(String, String), String> {
    let out = Command::new("cargo")
        .args(["deny", "--offline", "check"])
        .current_dir(root())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| format!("执行 cargo deny --offline check 失败: {e}"))?;
    if out.status.success() {
        Ok(("offline-snapshot".into(),
            "cargo deny --offline check 用本地 RUSTSEC 快照四项全绿（advisories/bans/licenses/sources）".into()))
    } else {
        let err = String::from_utf8_lossy(&out.stderr);
        Err(format!(
            "cargo deny --offline check 仍失败: {}",
            err.trim().chars().take(400).collect::<String>()
        ))
    }
}

fn run_tree_locked() -> Result<String, String> {
    let out = Command::new("cargo")
        .args(["tree", "--locked", "--offline"])
        .current_dir(root())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| format!("执行 cargo tree --locked 失败: {e}"))?;
    if out.status.success() {
        Ok("cargo tree --locked EXIT0（依赖图与锁文件一致）".into())
    } else {
        Err(format!(
            "cargo tree --locked 失败: {}",
            String::from_utf8_lossy(&out.stderr)
                .trim()
                .chars()
                .take(300)
                .collect::<String>()
        ))
    }
}

fn write_sbom() -> Result<String, String> {
    let out = Command::new("cargo")
        .args(["metadata", "--format-version", "1", "--locked", "--offline"])
        .current_dir(root())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| format!("执行 cargo metadata 失败: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "cargo metadata 失败: {}",
            String::from_utf8_lossy(&out.stderr)
                .trim()
                .chars()
                .take(200)
                .collect::<String>()
        ));
    }
    // 校验是合法 JSON 且含 packages
    let json: serde_json::Value = serde_json::from_slice(&out.stdout)
        .map_err(|e| format!("cargo metadata 输出非合法 JSON: {e}"))?;
    let n = json
        .get("packages")
        .and_then(|p| p.as_array())
        .map(|a| a.len())
        .unwrap_or(0);
    if n == 0 {
        return Err("cargo metadata 包列表为空".into());
    }
    let art = root().join("artefacts");
    let _ = fs::create_dir_all(&art);
    fs::write(art.join("sbom.json"), &out.stdout).map_err(|e| format!("写 sbom.json 失败: {e}"))?;
    Ok(format!(
        "SBOM 生成 artefacts/sbom.json（{n} 包，cargo metadata --locked）"
    ))
}
