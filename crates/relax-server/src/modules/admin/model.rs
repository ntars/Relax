//! 管理模型（C3.7，对齐 5.10 admin/status 与 storage/quota 响应）。

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

/// 家庭总配额（手册 4.7：200 GiB，limits.totalQuotaBytes）。
pub const TOTAL_QUOTA_BYTES: i64 = 200 * 1024 * 1024 * 1024;
/// 单文件上传上限（手册 4.7：2 GiB，limits.maxFileBytes）。
pub const MAX_FILE_BYTES: i64 = 2 * 1024 * 1024 * 1024;
/// 磁盘可用下限（手册：低于 100 GiB 拒绝新上传）。
pub const MIN_FREE_BYTES: i64 = 100 * 1024 * 1024 * 1024;

/// GET /storage/quota 响应。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuotaReport {
    pub used_bytes: i64,
    pub total_bytes: i64,
    /// 按 source 统计已用字节（nas/photo/upload…）。
    pub by_source: BTreeMap<String, i64>,
}

/// GET /admin/status 响应（等同 relax doctor 的可读摘要）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StatusReport {
    pub version: String,
    pub schema_version: i64,
    pub members: i64,
    pub files: i64,
    pub audit_entries: i64,
    pub used_bytes: i64,
    pub total_bytes: i64,
    pub quota_ok: bool,
    /// 进程运行时长（秒，单调不减）；运维台「服务状态」面板。
    pub uptime_secs: u64,
    /// 当前活跃 SSE 连接数（每设备 1 条）；运维台「服务状态」面板。
    pub sse_connections: usize,
    /// 最近一次错误码（1001 起），健康心跳成功后清零；运维台「最近错误数」极简口径。
    pub last_error_code: u16,
}

/// GET/PUT /admin/config 的系统基础配置（`config.local.json` 的可读视图，仅 OWNER）。
/// 每字段带 `effect` 标注改后生效范围：`immediate`（下次请求即生效）/ `restart`（重启生效）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SystemConfig {
    /// 监听地址（重启生效）。
    pub listen_host: String,
    /// 监听端口（重启生效）。
    pub listen_port: u16,
    /// 隧道模式：none / frp / tailscale（重启生效）。
    pub tunnel_mode: String,
    /// 新闻源白名单（立即生效：下次抓取即按新清单）。
    pub feed_allowlist: Vec<String>,
    /// 每日备份小时（0-23，立即生效：下次调度读取）。
    pub backup_daily_hour: u8,
    /// 异地备份目录（立即生效）。
    pub backup_offsite_dir: Option<String>,
}

impl SystemConfig {
    /// 各字段生效范围标注（运维台配置卡片展示用）。
    pub fn effect_map() -> &'static [(u32, &'static str)] {
        &[
            (0, "restart"),
            (1, "restart"),
            (2, "restart"),
            (3, "immediate"),
            (4, "immediate"),
            (5, "immediate"),
        ]
    }
}
