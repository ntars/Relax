//! JSON 行日志：tracing-subscriber 的 json() 格式（手册 3.x）。
//! 启动期 init 返回 Result，调用方以 `// fail-fast:` 注释决定如何处理。
//! 运维台日志面板：`ring` 环形缓冲（in-memory，tracing 层入环）。

use std::collections::VecDeque;
use std::sync::LazyLock;
use std::sync::Mutex;
use tracing::Event;
use tracing_subscriber::fmt;
use tracing_subscriber::registry::LookupSpan;
use tracing_subscriber::Layer;

/// 环形缓冲容量（最近 N 条；超出丢弃最旧）。
pub const RING_CAP: usize = 4096;

/// 一条日志入环的最小单元（级别 + 时间戳 + 目标 + 渲染消息）。
#[derive(Debug, Clone, Default)]
pub struct LogEntry {
    /// 单调序号（SSE 尾随 id / 分页 cursor）。
    pub id: u64,
    /// TRACE/DEBUG/INFO/WARN/ERROR。
    pub level: String,
    /// RFC3339 时间戳。
    pub time: String,
    /// tracing 目标（模块路径）。
    pub target: String,
    /// 渲染后的消息体（JSON 串）。
    pub message: String,
}

/// 进程级环形缓冲（最近 `RING_CAP` 条；tracing 层写入）。
#[derive(Default)]
pub struct Ring {
    entries: Mutex<VecDeque<LogEntry>>,
    next_id: Mutex<u64>,
}

/// 默认全局缓冲（运维台日志面板读它）。
pub static RING: LazyLock<Ring> = LazyLock::new(Ring::default);

impl Ring {
    pub fn new() -> Self {
        Self::default()
    }

    /// 入环一条（容量满则丢最旧）。
    pub fn push(&self, level: &str, target: &str, message: &str) {
        let mut id = self.next_id.lock().unwrap_or_else(|e| e.into_inner());
        *id += 1;
        let id = *id;
        let time = chrono::Utc::now().to_rfc3339();
        let mut q = self.entries.lock().unwrap_or_else(|e| e.into_inner());
        q.push_back(LogEntry {
            id,
            level: level.to_string(),
            time,
            target: target.to_string(),
            message: message.to_string(),
        });
        while q.len() > RING_CAP {
            q.pop_front();
        }
    }

    /// 取最近 `limit` 条（倒序：新在前）；`level`/`keyword` 过滤。
    pub fn latest(
        &self,
        limit: usize,
        level: Option<&str>,
        keyword: Option<&str>,
    ) -> Vec<LogEntry> {
        let q = self.entries.lock().unwrap_or_else(|e| e.into_inner());
        q.iter()
            .rev()
            .filter(|e| match level {
                Some(l) => e.level.eq_ignore_ascii_case(l),
                None => true,
            })
            .filter(|e| match keyword {
                Some(k) if !k.is_empty() => {
                    e.message.contains(k) || e.target.contains(k)
                }
                _ => true,
            })
            .take(limit)
            .cloned()
            .collect()
    }
}

/// 字段访问器：手动拼 JSON 字段体（tracing 0.1 的 `Field::name()` 返回 `&str`，
/// 无 `Option` 包装；错误字段走 `record_debug` 兜底，不覆写 `record_error` 避免 trait 签名坑）。
struct FieldsVisitor<'a> {
    out: &'a mut String,
}

impl FieldsVisitor<'_> {
    fn push(&mut self, name: &str, value: &str) {
        if !self.out.is_empty() {
            self.out.push(',');
        }
        // JSON 字符串转义：`"` → `\"`，`\` → `\\`。
        let v = escape(value);
        self.out.push_str(&format!("\"{}\":\"{}\"", name, v));
    }
}

/// JSON 字符串转义（单引号/双引号/反斜杠/换行）。
fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 8);
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            _ => out.push(c),
        }
    }
    out
}

impl tracing::field::Visit for FieldsVisitor<'_> {
    fn record_debug(&mut self, key: &tracing::field::Field, value: &dyn std::fmt::Debug) {
        let s = key.name();
        self.push(s, &format!("{:?}", value));
    }
    fn record_str(&mut self, key: &tracing::field::Field, value: &str) {
        let s = key.name();
        self.push(s, value);
    }
    fn record_i64(&mut self, key: &tracing::field::Field, value: i64) {
        let s = key.name();
        self.push(s, &value.to_string());
    }
    fn record_u64(&mut self, key: &tracing::field::Field, value: u64) {
        let s = key.name();
        self.push(s, &value.to_string());
    }
    fn record_f64(&mut self, key: &tracing::field::Field, value: f64) {
        let s = key.name();
        self.push(s, &value.to_string());
    }
    fn record_bool(&mut self, key: &tracing::field::Field, value: bool) {
        let s = key.name();
        self.push(s, &value.to_string());
    }
}

/// 渲染事件字段为 `{...}` JSON 对象体（无字段事件 → 空对象）。
fn render_fields(event: &Event<'_>) -> String {
    let mut inner = String::new();
    event.record(FieldsVisitor { out: &mut inner });
    format!("{{{inner}}}")
}

/// 渲染单事件为 JSON 串：`{"timestamp":..,"level":..,"target":..,"fields":{...}}`。
fn render_json(meta: &tracing::Metadata<'_>, event: &Event<'_>) -> String {
    let level = match *meta.level() {
        tracing::Level::TRACE => "TRACE",
        tracing::Level::DEBUG => "DEBUG",
        tracing::Level::INFO => "INFO",
        tracing::Level::WARN => "WARN",
        tracing::Level::ERROR => "ERROR",
    };
    format!(
        "{{\"timestamp\":\"{}\",\"level\":\"{}\",\"target\":\"{}\",\"fields\":{}}}",
        chrono::Utc::now().to_rfc3339(),
        level,
        meta.target(),
        render_fields(event)
    )
}

/// tracing 层：每条事件渲染成 JSON 串入环（供 `/admin/logs`）。
struct RingLayer;

impl<S> Layer<S> for RingLayer
where
    S: tracing::Subscriber + for<'span> LookupSpan<'span>,
{
    fn on_event(&self, event: &Event<'_>, _ctx: tracing_subscriber::layer::Context<'_, S>) {
        let meta = event.metadata();
        let text = render_json(meta, event);
        let level = match *meta.level() {
            tracing::Level::TRACE => "TRACE",
            tracing::Level::DEBUG => "DEBUG",
            tracing::Level::INFO => "INFO",
            tracing::Level::WARN => "WARN",
            tracing::Level::ERROR => "ERROR",
        };
        RING.push(level, meta.target(), &text);
    }
}

/// 初始化 JSON 日志（console），RUST_LOG 控制级别（默认 info）。
/// 重复初始化返回 Err，调用方忽略即可。
pub fn init_json_logging() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let filter = tracing_subscriber::EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info"));
    fmt()
        .json()
        .with_env_filter(filter)
        .with_target(true)
        .with_current_span(false)
        .try_init()?;
    Ok(())
}

/// 安装「console JSON + 环形缓冲」双轨（serve/bin 用本函数，面板才有数据）。
/// 重复调用静默忽略（global subscriber 单例）。
pub fn install_ring() {
    let filter = tracing_subscriber::EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info"));
    let _ = tracing::subscriber::set_global_default(
        tracing_subscriber::registry()
            .with(RingLayer)
            .with(
                fmt()
                    .json()
                    .with_env_filter(filter)
                    .with_target(true)
                    .with_current_span(false),
            ),
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ring_push_and_latest_with_filters() {
        let ring = Ring::new();
        ring.push("INFO", "relax::auth", "login ok");
        ring.push("WARN", "relax::auth", "totp mismatch");
        ring.push("INFO", "relax::chat", "send ok");
        assert_eq!(ring.latest(10, None, None).len(), 3);
        let warns = ring.latest(10, Some("WARN"), None);
        assert_eq!(warns.len(), 1);
        assert!(warns[0].message.contains("totp"));
        let chat = ring.latest(10, None, Some("chat"));
        assert_eq!(chat.len(), 1);
        assert!(chat[0].target.contains("chat"));
    }

    #[test]
    fn ring_evicts_oldest_beyond_cap() {
        let ring = Ring::new();
        for i in 0..(RING_CAP + 100) {
            ring.push("INFO", "t", &format!("m{i}"));
        }
        let all = ring.latest(RING_CAP + 10, None, None);
        assert_eq!(all.len(), RING_CAP);
        assert!(all[0].message.ends_with(&(RING_CAP + 99).to_string()));
    }
}
