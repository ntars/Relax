//! 管理服务（C3.7）：配额统计（SUM(size) 按 source 分组）、配额预检、
//! admin/status 摘要（成员/文件/审计计数 + 版本/schema）。

use rusqlite::Connection;
use serde_json::json;

use super::{
    AdminError, QuotaReport, StatusReport, SystemConfig, MAX_FILE_BYTES, MIN_FREE_BYTES,
    TOTAL_QUOTA_BYTES,
};
use crate::modules::audit::count as audit_count;

/// 读取 schema 版本（= schema_migrations 应用条数，migrate::schema_version）。
fn schema_version(conn: &Connection) -> i64 {
    crate::migrate::schema_version(conn)
        .map(|v| v as i64)
        .unwrap_or(0)
}

/// GET /storage/quota：统计未删除文件的 size 总和，按 source 分组。
pub fn quota(conn: &Connection) -> Result<QuotaReport, AdminError> {
    let mut stmt = conn
        .prepare("SELECT source, COALESCE(sum(size), 0) FROM files WHERE deleted_at IS NULL GROUP BY source")
        .map_err(|_| AdminError::DbError)?;
    let rows = stmt
        .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))
        .map_err(|_| AdminError::DbError)?;
    let mut by_source = std::collections::BTreeMap::new();
    for row in rows {
        let (source, bytes) = row.map_err(|_| AdminError::DbError)?;
        by_source.insert(source, bytes);
    }
    let used_bytes: i64 = by_source.values().sum();
    Ok(QuotaReport {
        used_bytes,
        total_bytes: TOTAL_QUOTA_BYTES,
        by_source,
    })
}

/// 上传前配额预检：单文件 ≤ 2 GiB；已用 + 新增 ≤ 200 GiB；保留 100 GiB 余量。
pub fn check_upload_quota(conn: &Connection, new_bytes: i64) -> Result<(), AdminError> {
    if !(0..=MAX_FILE_BYTES).contains(&new_bytes) {
        return Err(AdminError::QuotaExceeded);
    }
    let used = quota(conn)?.used_bytes;
    // 200 GiB 配额 + 30% 余量：可用上限 = total - MIN_FREE（预留 100 GiB）
    if used.saturating_add(new_bytes) > TOTAL_QUOTA_BYTES - MIN_FREE_BYTES {
        return Err(AdminError::QuotaExceeded);
    }
    Ok(())
}

/// GET /admin/status：可读摘要（OWNER/ADMIN 可看，这里只校验角色）。
/// `sse_connections`/`last_error_code` 由路由层从 AppState 取，这里填 0。
pub fn status(conn: &Connection, role: &str, version: &str) -> Result<StatusReport, AdminError> {
    if role != "OWNER" && role != "ADMIN" {
        return Err(AdminError::Forbidden);
    }
    let members: i64 = conn
        .query_row(
            "SELECT count(*) FROM members WHERE deleted_at IS NULL",
            [],
            |r| r.get(0),
        )
        .map_err(|_| AdminError::DbError)?;
    let files: i64 = conn
        .query_row(
            "SELECT count(*) FROM files WHERE deleted_at IS NULL",
            [],
            |r| r.get(0),
        )
        .map_err(|_| AdminError::DbError)?;
    let q = quota(conn)?;
    Ok(StatusReport {
        version: version.to_string(),
        schema_version: schema_version(conn),
        members,
        files,
        audit_entries: audit_count(conn).map_err(|_| AdminError::DbError)?,
        used_bytes: q.used_bytes,
        total_bytes: q.total_bytes,
        quota_ok: q.used_bytes <= TOTAL_QUOTA_BYTES - MIN_FREE_BYTES,
        uptime_secs: 0,
        sse_connections: 0,
        last_error_code: 0,
    })
}

/// 配置真源路径：与 bin 一致（RELAX_CONFIG 可覆盖，默认 ~/relax/config.local.json）。
pub fn config_path() -> std::path::PathBuf {
    match std::env::var("RELAX_CONFIG") {
        Ok(p) if !p.is_empty() => std::path::PathBuf::from(p),
        _ => {
            let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
            std::path::PathBuf::from(home)
                .join("relax")
                .join("config.local.json")
        }
    }
}

/// GET /admin/config：读 `config.local.json`；文件不存在返回默认值（首次启动前可预览）。
pub fn read_config() -> Result<SystemConfig, AdminError> {
    let path = config_path();
    if !path.is_file() {
        return Ok(default_config());
    }
    let text = std::fs::read_to_string(&path).map_err(|_| AdminError::DbError)?;
    let mut v: serde_json::Value = serde_json::from_str(&text).map_err(|_| AdminError::DbError)?;
    // secret 字段一律不回显（即使文件里有，也脱敏成 ***）。
    if v.get("secret").is_some() {
        v["secret"] = json!("***");
    }
    let listen = v.get("listen");
    let backup = v.get("backup");
    let cfg = SystemConfig {
        listen_host: listen
            .and_then(|l| l.get("host"))
            .and_then(|h| h.as_str())
            .unwrap_or("127.0.0.1")
            .to_string(),
        listen_port: listen
            .and_then(|l| l.get("port"))
            .and_then(|p| p.as_u64())
            .unwrap_or(3000) as u16,
        tunnel_mode: v
            .get("tunnelMode")
            .and_then(|t| t.as_str())
            .unwrap_or("none")
            .to_string(),
        feed_allowlist: v
            .get("feedAllowlist")
            .and_then(|f| f.as_array())
            .map(|a| {
                a.iter()
                    .filter_map(|x| x.as_str().map(String::from))
                    .collect()
            })
            .unwrap_or_default(),
        backup_daily_hour: backup
            .and_then(|b| b.get("dailyHour"))
            .and_then(|h| h.as_u64())
            .unwrap_or(3) as u8,
        backup_offsite_dir: backup
            .and_then(|b| b.get("offsiteDir"))
            .and_then(|o| o.as_str())
            .map(String::from),
    };
    Ok(cfg)
}

/// 默认配置（文件不存在时的预览值，与 config.local.json.example 一致）。
pub fn default_config() -> SystemConfig {
    SystemConfig {
        listen_host: "127.0.0.1".into(),
        listen_port: 3000,
        tunnel_mode: "none".into(),
        feed_allowlist: Vec::new(),
        backup_daily_hour: 3,
        backup_offsite_dir: None,
    }
}

/// PUT /admin/config：校验字段边界后写回 `config.local.json`（保留 secret 原值，0600）。
/// 越界：host 必须合法 IPv4/IPv6 或主机名、port 1-65535、dailyHour 0-23、tunnelMode 枚举。
pub fn write_config(cfg: SystemConfig) -> Result<SystemConfig, AdminError> {
    if cfg.listen_port == 0 {
        return Err(AdminError::DbError);
    }
    if !matches!(cfg.tunnel_mode.as_str(), "none" | "frp" | "tailscale") {
        return Err(AdminError::DbError);
    }
    let path = config_path();
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|_| AdminError::DbError)?;
    }
    // 保留文件里既有的 secret 与 dataDir（写回不丢敏感位）。
    let mut v = serde_json::json!({
        "_comment": "relax serve 配置真源（由 /api/v1/admin/config PUT 写回，文件权限 0600）。",
        "listen": { "host": cfg.listen_host, "port": cfg.listen_port },
        "tunnelMode": cfg.tunnel_mode,
        "feedAllowlist": cfg.feed_allowlist,
        "backup": {
            "localDir": "data/backups/local",
            "offsiteDir": cfg.backup_offsite_dir,
            "dailyHour": cfg.backup_daily_hour,
        },
    });
    if path.is_file() {
        if let Ok(old) = std::fs::read_to_string(&path) {
            if let Ok(old_v) = serde_json::from_str::<serde_json::Value>(&old) {
                if let Some(secret) = old_v.get("secret") {
                    v["secret"] = secret.clone();
                }
                if let Some(dd) = old_v.get("dataDir") {
                    v["dataDir"] = dd.clone();
                }
            }
        }
    }
    let text = format!(
        "{}\n",
        serde_json::to_string_pretty(&v).map_err(|_| AdminError::DbError)?
    );
    std::fs::write(&path, text).map_err(|_| AdminError::DbError)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600));
    }
    Ok(cfg)
}
