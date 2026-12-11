use crate::realtime::Connections;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};
use tokio::sync::RwLock;

#[derive(Clone)]
pub struct AppState {
    pub app_info: Arc<RwLock<AppInfo>>,
    /// SSE 连接注册表（每设备 1 条，新踢旧）；运维台 status 据此报连接数。
    pub connections: Connections,
    /// 进程启动时刻（Unix 秒），运维台 status 据此报运行时长。
    pub started_at: u64,
    /// 最近一次 4xx/5xx 错误码（运维台「最近错误数」极简口径：只记最近一条）。
    pub last_error: Arc<LastError>,
}

/// 进程级错误追踪：最近一次错误码（1001 起），0 = 无；`take` 读取并清零。
#[derive(Debug, Default)]
pub struct LastError {
    code: Mutex<u16>,
}

impl LastError {
    pub fn record(&self, code: u16) {
        *self.code.lock().unwrap_or_else(|e| e.into_inner()) = code;
    }

    /// 取最近错误码（无则 0）并清零。
    pub fn take(&self) -> u16 {
        let mut g = self.code.lock().unwrap_or_else(|e| e.into_inner());
        let v = *g;
        *g = 0;
        v
    }
}

impl AppState {
    pub fn new(app_info: AppInfo) -> Self {
        Self {
            app_info: Arc::new(RwLock::new(app_info)),
            connections: Connections::new(),
            started_at: now_secs(),
            last_error: Arc::new(Default::default()),
        }
    }

    /// 测试/占位用：空 AppInfo；路由装配时以 `with_state(真实 state)` 覆盖。
    pub fn for_testing() -> Self {
        Self::new(AppInfo {
            version: "0.0.0".to_string(),
        })
    }

    /// 进程运行时长（秒），单调不减。
    pub fn uptime_secs(&self) -> u64 {
        now_secs().saturating_sub(self.started_at)
    }
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

#[derive(Clone)]
pub struct AppInfo {
    pub version: String,
}
