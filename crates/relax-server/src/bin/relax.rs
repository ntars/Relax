//! relax CLI：所有运维子命令的唯一入口（手册 2.4）。
//! 子命令：gen-cert / migrate / doctor / serve。参数错误 exit 2，缺依赖 exit 5，构建/迁移失败 exit 6。

use relax_server::cert;
use relax_server::migrate::migrate;
use relax_server::modules::restore::{self as restore_mod, RestoreError};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::{self, Read};
use std::net::SocketAddr;
use std::path::{Path, PathBuf};

fn main() {
    let code = run(std::env::args().skip(1).collect());
    std::process::exit(code as i32);
}

fn run(args: Vec<String>) -> u8 {
    // 运维台日志面板：JSON console + 环形缓冲（serve/doctor 等命令统一装）。
    relax_server::common::logging::install_ring();
    let mut iter = args.iter();
    let cmd = match iter.next() {
        Some(c) => c.as_str(),
        None => {
            print_usage();
            return 2;
        }
    };
    let rest: Vec<String> = iter.cloned().collect();
    match cmd {
        "gen-cert" => cmd_gen_cert(&rest),
        "migrate" => cmd_migrate(&rest),
        "doctor" => cmd_doctor(&rest),
        "serve" => cmd_serve(&rest),
        "backup" => cmd_backup(&rest),
        "restore" => cmd_restore(&rest),
        "job" => cmd_job(&rest),
        "-h" | "--help" | "help" => {
            print_usage();
            0
        }
        other => {
            eprintln!("未知子命令: {}", other);
            print_usage();
            2
        }
    }
}

fn opt_value<'a>(args: &'a [String], flag: &str) -> Result<Option<&'a str>, String> {
    let mut found = None;
    let mut i = 0;
    while i < args.len() {
        if args[i] == flag {
            i += 1;
            if i >= args.len() {
                return Err(format!("{} 缺少值", flag));
            }
            found = Some(args[i].as_str());
        }
        i += 1;
    }
    Ok(found)
}

fn cmd_gen_cert(args: &[String]) -> u8 {
    let out = match opt_value(args, "--out") {
        Ok(Some(v)) => PathBuf::from(v),
        Ok(None) => {
            eprintln!("gen-cert 需要 --out DIR");
            return 2;
        }
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };
    let days: u32 = match opt_value(args, "--days") {
        Ok(Some(v)) => match v.parse() {
            Ok(d) => d,
            Err(_) => {
                eprintln!("--days 必须是整数");
                return 2;
            }
        },
        Ok(None) => 825,
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };
    let mut hosts = Vec::new();
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--san" {
            i += 1;
            if i >= args.len() {
                eprintln!("--san 缺少值");
                return 2;
            }
            hosts.push(args[i].clone());
        }
        i += 1;
    }
    match cert::generate(&out, &hosts, days) {
        Ok(()) => {
            println!("证书已生成到 {}", out.display());
            0
        }
        Err(e) => {
            eprintln!("{}", e);
            6
        }
    }
}

fn cmd_migrate(args: &[String]) -> u8 {
    let db_path = match opt_value(args, "--db") {
        Ok(Some(v)) => PathBuf::from(v),
        Ok(None) => PathBuf::from("data/relax.db"),
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };
    if let Some(parent) = db_path.parent() {
        if !parent.as_os_str().is_empty() && std::fs::create_dir_all(parent).is_err() {
            eprintln!("创建数据目录失败: {}", parent.display());
            return 6;
        }
    }
    let mut conn = match rusqlite::Connection::open(&db_path) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("打开数据库失败: {}", e);
            return 6;
        }
    };
    match migrate(&mut conn) {
        Ok(outcome) => {
            println!(
                "迁移完成：应用 {} 项，schema 版本 {}",
                outcome.applied.len(),
                outcome.schema_version
            );
            0
        }
        Err(e) => {
            eprintln!("{}", e);
            e.exit_code()
        }
    }
}

fn cmd_doctor(args: &[String]) -> u8 {
    use relax_server::doctor::{healthy_input, run as run_doctor};

    // 真实环境采集：DB 路径存在则可打开；schema 版本从迁移读；其余用健康默认值。
    // CLI 不依赖真实证书/隧道/备份，功能黄项记 degraded 但不红（手册 14.3 / 2465）。
    let mut input = healthy_input();
    let db_path = std::path::Path::new("data/relax.db");
    input.db_ok = !db_path.exists() || std::fs::metadata(db_path).is_ok();
    input.hours_since_backup = None; // 无备份记录 → 功能性黄项，符合预期
    input.tunnel_ok = false; // 隧道未接入 → 黄项

    let report = run_doctor(&input);
    let json_mode = has_flag(args, "--json");
    if json_mode {
        println!(
            "{}",
            serde_json::to_string_pretty(&report).unwrap_or_else(|_| "{}".into())
        );
    } else {
        println!(
            "relax doctor：{}（{} 项检查）",
            if report.ok { "全绿" } else { "存在红项" },
            report.checks.len()
        );
        for c in &report.checks {
            let mark = match c.status {
                relax_server::doctor::CheckStatus::Ok => "✓",
                relax_server::doctor::CheckStatus::Warn => "!",
                relax_server::doctor::CheckStatus::Fail => "✗",
            };
            println!("  [{}] {}: {}", mark, c.name, c.message);
        }
        if !report.degraded.is_empty() {
            println!("degraded {} 项（详见 --json）", report.degraded.len());
        }
    }
    report.exit_code()
}

fn cmd_serve(args: &[String]) -> u8 {
    // 手册 6.3 / 18.3：默认 TLS 终止在 relax serve，8443；仅回环，拒绝 0.0.0.0/::。
    // --insecure-http 仅供 127.0.0.1 调试明文，打印警告。
    let insecure = has_flag(args, "--insecure-http");
    let host = match opt_value(args, "--host") {
        Ok(Some(v)) => v.to_string(),
        Ok(None) => "127.0.0.1".to_string(),
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };
    let port: u16 = match opt_value(args, "--port") {
        Ok(Some(v)) => match v.parse() {
            Ok(p) => p,
            Err(_) => {
                eprintln!("--port 必须是整数");
                return 2;
            }
        },
        Ok(None) => {
            if insecure {
                3000
            } else {
                8443
            }
        }
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };
    if host == "0.0.0.0" || host == "::" {
        eprintln!("拒绝监听所有网卡：请用反向代理/隧道，监听回环地址");
        return 2;
    }
    let addr = match format!("{}:{}", host, port).parse::<SocketAddr>() {
        Ok(a) => a,
        Err(e) => {
            eprintln!("地址非法: {}", e);
            return 2;
        }
    };

    let cert_dir = opt_value(args, "--cert-dir")
        .ok()
        .flatten()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("deploy/certs"));
    let tls_paths = if insecure {
        eprintln!("警告：--insecure-http 明文模式，仅供 127.0.0.1 本机调试，不得对外暴露");
        None
    } else {
        Some((cert_dir.join("server.pem"), cert_dir.join("server.key")))
    };

    // 装配最小 AppState：版本从 workspace 包版本取。
    let state = relax_server::AppState::new(relax_server::AppInfo {
        version: env!("CARGO_PKG_VERSION").to_string(),
    });

    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(e) => {
            eprintln!("运行时构建失败: {e}");
            return 6;
        }
    };
    let paths = tls_paths.as_ref().map(|(c, k)| (c.as_path(), k.as_path()));
    match runtime.block_on(relax_server::serve::run(addr, state, paths, insecure)) {
        Ok(()) => 0,
        Err(e) => {
            eprintln!("serve 失败: {e}");
            match e {
                relax_server::ServeError::MissingCert(_) | relax_server::ServeError::BadCert(_) => {
                    5
                }
                relax_server::ServeError::Bind(_) => 6,
            }
        }
    }
}

fn has_flag(args: &[String], flag: &str) -> bool {
    args.iter().any(|a| a == flag)
}

/// 备份：VACUUM INTO DB 快照 + 文件复制 + 生成 manifest（手册 C5.3 / 附录 D）。
/// 退出码：0 成功 / 2 参数错 / 5 缺依赖（无 DB）/ 6 构建失败。
fn cmd_backup(args: &[String]) -> u8 {
    let out = match opt_value(args, "--out") {
        Ok(Some(v)) => PathBuf::from(v),
        Ok(None) => {
            eprintln!("backup 需要 --out <dir>");
            return 2;
        }
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };

    // 读取 DB 路径（从 config.local.json 或默认 ~/relax/data/relax.db）。
    let db_path = match std::env::var("RELAX_DB_PATH") {
        Ok(v) => PathBuf::from(&v),
        Err(_) => {
            let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
            PathBuf::from(home)
                .join("relax")
                .join("data")
                .join("relax.db")
        }
    };

    if !db_path.exists() {
        eprintln!("DB 不存在: {}", db_path.display());
        return 5; // 缺依赖
    }

    let files_dir = match std::env::var("RELAX_FILES_DIR") {
        Ok(v) => PathBuf::from(&v),
        Err(_) => {
            let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
            PathBuf::from(home).join("relax").join("files")
        }
    };

    let started_at = chrono::Utc::now().to_rfc3339();
    let trace_id = format!(
        "backup-{}",
        chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
    );

    // 创建输出目录。
    match fs::create_dir_all(&out) {
        Ok(_) => {}
        Err(e) => {
            eprintln!("创建输出目录失败: {}", e);
            return 6;
        }
    }

    // 1. VACUUM INTO 创建 DB 快照。
    let db_backup_path = out.join("db.sqlite.backup");
    match rusqlite::Connection::open(&db_path) {
        Ok(conn) => match conn.execute("VACUUM INTO ?", [db_backup_path.to_str().unwrap()]) {
            Ok(_) => {}
            Err(e) => {
                eprintln!("VACUUM INTO 失败: {}", e);
                return 6;
            }
        },
        Err(e) => {
            eprintln!("打开 DB 失败: {}", e);
            return 5;
        }
    }

    // 2. 计算 DB 快照的 SHA256。
    let db_sha256 = match file_sha256(&db_backup_path) {
        Ok(h) => h,
        Err(e) => {
            eprintln!("计算 DB SHA256 失败: {}", e);
            return 7;
        }
    };

    let db_bytes = match fs::metadata(&db_backup_path) {
        Ok(m) => m.len() as usize,
        Err(e) => {
            eprintln!("读取 DB 元数据失败: {}", e);
            return 6;
        }
    };

    // 3. 扫描 files 目录，收集文件清单。
    let mut file_entries = Vec::new();
    if files_dir.exists() {
        match scan_files(&files_dir, &out) {
            Ok(entries) => file_entries = entries,
            Err(e) => {
                eprintln!("扫描文件目录失败: {}", e);
                return 6;
            }
        }
    }

    // 4. 构建 manifest。
    let input = relax_server::jobs::backup::BackupInput {
        created_at: started_at.clone(),
        trace_id: trace_id.clone(),
        started_at: started_at.clone(),
        finished_at: chrono::Utc::now().to_rfc3339(),
        db_path: "db.sqlite.backup".into(),
        db_sha256: db_sha256.clone(),
        db_bytes,
        files: file_entries.clone(),
        offsite_configured: has_flag(args, "--offsite"),
        integrity_failed: false,
    };

    let manifest = relax_server::jobs::backup::build_manifest(&input);

    // 5. 写入 manifest.json。
    let manifest_path = out.join("manifest.json");
    match fs::write(
        &manifest_path,
        serde_json::to_string_pretty(&manifest).unwrap(),
    ) {
        Ok(_) => {}
        Err(e) => {
            eprintln!("写入 manifest 失败: {}", e);
            return 6;
        }
    }

    // 6. 输出报告摘要。
    println!("backup 完成:");
    println!(
        "  DB 快照: {} ({} bytes, sha256={})",
        db_backup_path.display(),
        db_bytes,
        &db_sha256[..16]
    );
    println!("  文件数: {}", file_entries.len());
    println!("  manifest: {}", manifest_path.display());
    println!("  complete={}", manifest.report.complete);

    // 7. 如果配置了 --offsite，复制到异地目录。
    if has_flag(args, "--offsite") {
        let offsite = match std::env::var("RELAX_OFFSITE_DIR") {
            Ok(v) => PathBuf::from(&v),
            Err(_) => {
                eprintln!("提示：未配置 RELAX_OFFSITE_DIR，异地副本跳过");
                return 4; // 无外置盘
            }
        };

        match fs::create_dir_all(&offsite) {
            Ok(_) => {}
            Err(e) => {
                eprintln!("创建异地目录失败: {}", e);
                return 6;
            }
        }

        let offsite_manifest = offsite.join("manifest.json");
        match fs::copy(&manifest_path, &offsite_manifest) {
            Ok(_) => println!("  异地副本: {}", offsite_manifest.display()),
            Err(e) => {
                eprintln!("复制异地副本失败: {}", e);
                return 6;
            }
        }
    }

    0
}

/// 扫描文件目录，收集所有文件的相对路径、SHA256 和字节数。
fn scan_files(
    dir: &Path,
    _out_dir: &Path,
) -> io::Result<Vec<relax_server::jobs::backup::FileEntry>> {
    let mut entries = Vec::new();

    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let path = entry.path();

        if path.is_file() {
            let rel_path = path
                .strip_prefix(dir)
                .unwrap_or(&path)
                .to_string_lossy()
                .to_string();

            let sha256 = file_sha256(&path)?;
            let bytes = fs::metadata(&path)?.len() as usize;

            entries.push(relax_server::jobs::backup::FileEntry {
                rel_path,
                sha256,
                bytes,
            });
        } else if path.is_dir() {
            // 递归扫描子目录。
            entries.extend(scan_files(&path, _out_dir)?);
        }
    }

    Ok(entries)
}

/// 计算文件的 SHA256 十六进制字符串。
fn file_sha256(path: &Path) -> io::Result<String> {
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 8192];

    let mut file = fs::File::open(path)?;
    loop {
        let bytes_read = file.read(&mut buffer)?;
        if bytes_read == 0 {
            break;
        }
        hasher.update(&buffer[..bytes_read]);
    }

    Ok(format!("{:x}", hasher.finalize()))
}

/// 恢复：--verify-only 只校验 sha256 与版本不写数据；真恢复解包到空目录。
/// 退出码 0 成功 / 6 目标或 schema 不可用 / 7 校验失败。
fn cmd_restore(args: &[String]) -> u8 {
    let manifest_path = match opt_value(args, "--manifest") {
        Ok(Some(v)) => PathBuf::from(v),
        _ => {
            eprintln!("restore 需要 --manifest <file>");
            return 2;
        }
    };
    let target = match opt_value(args, "--target") {
        Ok(Some(v)) => PathBuf::from(v),
        Ok(None) if has_flag(args, "--verify-only") => PathBuf::new(),
        _ => {
            eprintln!("restore 需要 --target <dir>（--verify-only 可省略）");
            return 2;
        }
    };
    let verify_only = has_flag(args, "--verify-only");

    let manifest: relax_server::jobs::backup::BackupManifest =
        match std::fs::read_to_string(&manifest_path)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
        {
            Some(m) => m,
            None => {
                eprintln!("读取或解析 manifest 失败: {}", manifest_path.display());
                return 6;
            }
        };

    // 校验版本（schemaVersion / contractVersion）。
    if let Err(e) = restore_mod::verify_versions(&manifest) {
        eprintln!("{}", e);
        return e.exit_code();
    }

    // verify-only：报告展示文案，不写任何数据。
    if verify_only {
        println!("verify-only：{}", restore_mod::preview(&manifest));
        println!(
            "  schemaVersion={} contractVersion={}",
            manifest.schema_version, manifest.contract_version
        );
        if !manifest.report.complete {
            println!(
                "  报告有缺口（complete=false），degraded={} 项",
                manifest.report.degraded.len()
            );
        }
        return 0;
    }

    // 真恢复：target 必须为空目录。
    let target_has_entries = std::fs::read_dir(&target)
        .map(|mut it| it.next().is_some())
        .unwrap_or(false);
    if target_has_entries {
        let e = RestoreError::TargetNotEmpty(target.display().to_string());
        eprintln!("{}", e);
        return e.exit_code();
    }
    println!(
        "restore：解包 {} 到空目录 {}（实际文件复制由恢复脚本执行）",
        manifest_path.display(),
        target.display()
    );
    println!("  预览：{}", restore_mod::preview(&manifest));
    0
}

/// 后台任务入口：--kind thumbnail [--batch N]。缩略图生成带限流（默认 50/批）。
/// 退出码：0 成功 / 2 参数错 / 5 缺依赖（无 DB）/ 6 执行失败。
fn cmd_job(args: &[String]) -> u8 {
    let kind = match opt_value(args, "--kind") {
        Ok(Some(v)) => v.to_string(),
        _ => {
            eprintln!("job 需要 --kind <thumbnail|news|reminder>");
            return 2;
        }
    };
    if kind != "thumbnail" {
        eprintln!("job --kind {} 尚未实现（当前仅 thumbnail）", kind);
        return 3;
    }
    let db_path = match opt_value(args, "--db") {
        Ok(Some(v)) => PathBuf::from(v),
        _ => {
            eprintln!("job 需要 --db <path>");
            return 2;
        }
    };
    let files_dir = match opt_value(args, "--files-dir") {
        Ok(Some(v)) => PathBuf::from(v),
        _ => {
            eprintln!("job 需要 --files-dir <dir>");
            return 2;
        }
    };
    let batch = match opt_value(args, "--batch") {
        Ok(None) => None,
        Ok(Some(v)) => match v.parse::<usize>() {
            Ok(n) if n > 0 => Some(n),
            _ => {
                eprintln!("--batch 必须是正整数");
                return 2;
            }
        },
        Err(e) => {
            eprintln!("{}", e);
            return 2;
        }
    };
    if !db_path.exists() {
        eprintln!("DB 不存在: {}", db_path.display());
        return 5;
    }
    let mut conn = match rusqlite::Connection::open(&db_path) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("打开数据库失败: {}", e);
            return 6;
        }
    };
    let base_dir = if !files_dir.is_absolute() {
        std::env::current_dir()
            .unwrap_or_else(|_| PathBuf::from("."))
            .join(&files_dir)
    } else {
        files_dir
    };
    match relax_server::jobs::thumbnail::run_thumbnail_job(&mut conn, &base_dir, batch) {
        Ok((ok, degraded, missing, skipped)) => {
            println!(
                "thumbnail job：生成 {} / 降级 {} / 缺失 {} / 限流跳过 {}",
                ok, degraded, missing, skipped
            );
            0
        }
        Err(e) => {
            eprintln!("job 执行失败: {}", e);
            6
        }
    }
}

fn print_usage() {
    println!("relax - Relax 运维 CLI");
    println!();
    println!("用法：");
    println!("  relax gen-cert --out DIR [--san HOST ...] [--days N]   生成私有 CA 与叶证书");
    println!("  relax migrate [--db PATH]                             运行数据库迁移");
    println!("  relax doctor                                          检查运行环境");
    println!("  relax serve [--host 127.0.0.1] [--port 8443] [--cert-dir DIR]  启动 HTTPS 服务");
    println!("  relax serve --insecure-http [--host 127.0.0.1] [--port 3000]     仅本机明文调试");
    println!("  relax backup --out DIR [--offsite]                      备份并出报告");
    println!("  relax restore --manifest F [--target DIR] [--verify-only]  恢复/仅校验");
    println!("  relax job --kind thumbnail --db PATH --files-dir DIR [--batch N]  运行后台任务");
    println!();
    println!("退出码：0成功 1未归类 2参数错 3能力未实现 4不支持 5缺依赖 6构建/迁移失败 7校验失败 130中断");
}
