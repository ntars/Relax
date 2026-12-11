//! 网络层 FFI（手册 2.7.5 步骤 2）：入网 / 登录 / 收发一条消息。
//! 边界铁律：TLS 与 HTTP 全在 Rust 侧，Dart 只拿到结果对象，永远不接触证书、
//! 不自己发请求、不拼 URL；错误按服务端 `error.code` 编码成 `"CODE:name"`。

use relax_client::net::{parse_envelope, ApiFailure};
use serde::{Deserialize, Serialize};

/// 会话结果：Dart 只持有 token 与身份展示字段，不再需要知道信封结构。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionOut {
    pub session_token: String,
    pub refresh_token: String,
    pub member_id: String,
    pub member_name: String,
    pub role: String,
}

/// 一条消息；`pending` 表示仍在本地 outbox 未落服务端。
/// 注意：`read_at` 用 `#[frb(skip_encode)]` 跳过编解码——该字段只在 FFI 返回值里
/// 以纯数据形式存在，不需要跨 FFI 边界的选项编解码。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MessageOut {
    pub id: String,
    pub content: String,
    pub sender_id: String,
    pub created_at: String,
    /// 当前登录者的已读时间（未读为 null）。
    #[serde(default)]
    pub read_at: Option<String>,
}

/// 入网参数：私签 CA 内嵌时 `ca_pem` 传空串。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EnrollArgs {
    pub base_url: String,
    pub ca_pem: String,
    pub invite_code: String,
    pub name: String,
    pub password: String,
    pub device_id: String,
    pub device_label: String,
}

/// 登录参数：`totp` 为空时按无二次验证处理。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LoginArgs {
    pub base_url: String,
    pub ca_pem: String,
    pub member_id: String,
    pub password: String,
    pub device_id: String,
    pub totp: String,
}

/// 发消息参数。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChatSendArgs {
    pub base_url: String,
    pub ca_pem: String,
    pub token: String,
    pub content: String,
}

/// 拉消息参数；`limit <= 0` 由调用方保证取默认页大小。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChatListArgs {
    pub base_url: String,
    pub ca_pem: String,
    pub token: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct SessionData {
    session_token: String,
    refresh_token: String,
    member: MemberData,
}

#[derive(Debug, Deserialize)]
struct MemberData {
    id: String,
    name: String,
    role: String,
}

// 服务端 chat 响应是 snake_case（routes/chat.rs 的 MessageResponse 未加 rename）。
#[derive(Debug, Deserialize)]
struct MessageData {
    id: String,
    content: String,
    sender_id: String,
    created_at: String,
    #[serde(default)]
    read_at: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ChatListData {
    messages: Vec<MessageData>,
}

/// 空 `ca_pem` 回落到内嵌 CA；非空则只信这张 CA（依旧关闭系统根）。
fn client(ca_pem: &str) -> Result<reqwest::Client, String> {
    let ca = if ca_pem.is_empty() {
        relax_client::net::embedded_ca_pem()
    } else {
        ca_pem
    };
    relax_client::net::http_client_with_ca(ca).map_err(|e| e.to_string())
}

/// 错误只暴露契约码与名字，绝不把错误正文当分支依据（手册 3.2）。
fn failure(f: ApiFailure) -> String {
    format!("{}:{}", f.code, f.name)
}

async fn post_json(
    c: &reqwest::Client,
    url: &str,
    token: &str,
    body: &serde_json::Value,
) -> Result<(u16, String), String> {
    let mut req = c.post(url).json(body);
    if !token.is_empty() {
        req = req.header("Authorization", format!("Bearer {token}"));
    }
    let resp = req.send().await.map_err(|e| e.to_string())?;
    let status = resp.status().as_u16();
    let text = resp.text().await.map_err(|e| e.to_string())?;
    Ok((status, text))
}

/// 幂等键：纳秒时间戳 + 进程内计数器，够保证同一进程内不撞；
/// 跨进进程去重靠服务端 applied_ops 表的 op_id 主键。
fn new_op_id() -> String {
    use std::sync::atomic::{AtomicU64, Ordering};
    static SEQ: AtomicU64 = AtomicU64::new(0);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!("op-{nanos}-{}", SEQ.fetch_add(1, Ordering::Relaxed))
}

/// 非 2xx 的错误文本：优先用契约码（Dart 按 `CODE:name` 分支），
/// 拿不到信封时才回落到 HTTP 状态码 + 原始正文，绝不静默成空串。
fn http_error(status: u16, body: &str) -> String {
    if let Ok(v) = serde_json::from_str::<serde_json::Value>(body) {
        if let Some(code) = v.pointer("/error/code").and_then(|c| c.as_u64()) {
            let name = v
                .pointer("/error/name")
                .and_then(|n| n.as_str())
                .unwrap_or("");
            return format!("{code}:{name}");
        }
    }
    format!("HTTP {status}: {body}")
}

fn ensure_ok(status: u16, body: &str) -> Result<String, String> {
    if (200..300).contains(&status) {
        Ok(body.to_string())
    } else {
        Err(http_error(status, body))
    }
}

fn to_session(body: &str) -> Result<SessionOut, String> {
    let data: SessionData = parse_envelope(body).map_err(failure)?;
    Ok(SessionOut {
        session_token: data.session_token,
        refresh_token: data.refresh_token,
        member_id: data.member.id,
        member_name: data.member.name,
        role: data.member.role,
    })
}

/// 入网：用邀请码创建设备与会话。
pub async fn enroll_ffi(args: EnrollArgs) -> Result<SessionOut, String> {
    let c = client(&args.ca_pem)?;
    let body = serde_json::json!({
        "inviteCode": args.invite_code,
        "name": args.name,
        "password": args.password,
        "deviceId": args.device_id,
        "deviceLabel": args.device_label,
    });
    let (status, text) = post_json(
        &c,
        &format!("{}/api/v1/auth/enroll", args.base_url),
        "",
        &body,
    )
    .await?;
    to_session(&ensure_ok(status, &text)?)
}

/// 登录：返回会话 token 与身份；认证失败按契约码返回。
pub async fn login_ffi(args: LoginArgs) -> Result<SessionOut, String> {
    let c = client(&args.ca_pem)?;
    let totp = if args.totp.is_empty() {
        serde_json::Value::Null
    } else {
        serde_json::Value::String(args.totp)
    };
    let body = serde_json::json!({
        "memberId": args.member_id,
        "password": args.password,
        "deviceId": args.device_id,
        "totp": totp,
    });
    let (status, text) = post_json(
        &c,
        &format!("{}/api/v1/auth/login", args.base_url),
        "",
        &body,
    )
    .await?;
    to_session(&ensure_ok(status, &text)?)
}

/// 发一条消息：服务端回显 MessageResponse（当前服务端实现不落库，见 PROGRESS 阻塞）。
pub async fn chat_send_ffi(args: ChatSendArgs) -> Result<MessageOut, String> {
    let c = client(&args.ca_pem)?;
    let body = serde_json::json!({ "content": args.content });
    // 写接口的幂等键（R-RELAX-06）：服务端缺这个头直接 2001。
    // 客户端 outbox 接入后由 outbox 固化该值；当前每次调用生成一个新的。
    let op_id = new_op_id();
    let resp = c
        .post(format!("{}/api/v1/chat", args.base_url))
        .header("Authorization", format!("Bearer {}", args.token))
        .header("Idempotency-Key", &op_id)
        .json(&body)
        .send()
        .await
        .map_err(|e| e.to_string())?;
    let status = resp.status().as_u16();
    let text = resp.text().await.map_err(|e| e.to_string())?;
    let text = ensure_ok(status, &text)?;
    let msg: MessageData = serde_json::from_str(&text).map_err(|e| e.to_string())?;
    Ok(MessageOut {
        id: msg.id,
        content: msg.content,
        sender_id: msg.sender_id,
        created_at: msg.created_at,
        read_at: msg.read_at,
    })
}

/// 拉消息列表：服务端当前返回空列表，接口形状按契约保留。
pub async fn chat_list_ffi(args: ChatListArgs) -> Result<Vec<MessageOut>, String> {
    let c = client(&args.ca_pem)?;
    let resp = c
        .get(format!("{}/api/v1/chat", args.base_url))
        .header("Authorization", format!("Bearer {}", args.token))
        .send()
        .await
        .map_err(|e| e.to_string())?;
    let status = resp.status().as_u16();
    let text = resp.text().await.map_err(|e| e.to_string())?;
    let text = ensure_ok(status, &text)?;
    let data: ChatListData = serde_json::from_str(&text).map_err(|e| e.to_string())?;
    Ok(data
        .messages
        .into_iter()
        .map(|m| MessageOut {
            id: m.id,
            content: m.content,
            sender_id: m.sender_id,
            created_at: m.created_at,
            read_at: m.read_at,
        })
        .collect())
}

/// 列表类资源的白名单：只允许这 7 个路径，避免把 FFI 变成任意 URL 取数器。
const LIST_RESOURCES: [&str; 7] = [
    "announcements",
    "birthdays",
    "files",
    "news",
    "photos",
    "routines",
    "schedules",
];

#[derive(Debug)]
pub struct ListArgs {
    pub base_url: String,
    pub ca_pem: String,
    pub token: String,
    pub resource: String,
}

/// 通用列表取数：返回服务端原始 JSON 文本（`{"schedules": []}` 这类形状），
/// Dart 侧按资源名取数组。资源名不在白名单时直接拒绝。
pub async fn list_resource_ffi(args: ListArgs) -> Result<String, String> {
    if !LIST_RESOURCES.contains(&args.resource.as_str()) {
        return Err(format!("4001:RESOURCE_UNKNOWN({})", args.resource));
    }
    let c = client(&args.ca_pem)?;
    let resp = c
        .get(format!("{}/api/v1/{}", args.base_url, args.resource))
        .header("Authorization", format!("Bearer {}", args.token))
        .send()
        .await
        .map_err(|e| e.to_string())?;
    let status = resp.status().as_u16();
    let text = resp.text().await.map_err(|e| e.to_string())?;
    ensure_ok(status, &text)
}
