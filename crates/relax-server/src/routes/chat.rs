//! 群聊路由：鉴权 → 幂等键 → 业务（`modules/chat`）。这里不再自己拼响应。
//! 写接口必须带 `Idempotency-Key`（R-RELAX-06），缺失一律 2001，避免重试造成重复消息。
use axum::{
    extract::Query,
    http::HeaderMap,
    routing::{get, post},
    Extension, Json, Router,
};
use serde::{Deserialize, Serialize};

use crate::{
    auth::middleware,
    common::{AppError, TraceId},
    modules::chat::{model as chat_model, service as chat_service},
    routes::require_cap,
};

/// 单家庭只有一个群聊：会话 id 固定，不开放建群。
const FAMILY_CONVERSATION: &str = "family";

#[derive(Debug, Deserialize)]
pub struct SendMessageRequest {
    pub content: String,
    #[serde(default)]
    pub at_users: Vec<String>,
    #[serde(default)]
    pub reply_to: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct MessageResponse {
    pub id: String,
    pub content: String,
    #[serde(default)]
    pub at_users: Vec<String>,
    #[serde(default)]
    pub reply_to: Option<String>,
    pub sender_id: String,
    pub created_at: String,
    /// 当前登录者的已读时间（未读为 null）；客户端据此展示已读态。
    pub read_at: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ChatListRequest {
    #[serde(default)]
    pub cursor: Option<String>,
    #[serde(default)]
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct ChatListResponse {
    pub messages: Vec<MessageResponse>,
    #[serde(default)]
    pub next_cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MarkReadRequest {
    pub message_ids: Vec<String>,
}

#[derive(Debug, Serialize)]
pub struct MarkReadResponse {
    pub marked_count: usize,
}

fn idempotency_key(headers: &HeaderMap, trace: &TraceId) -> Result<String, AppError> {
    headers
        .get("idempotency-key")
        .and_then(|v| v.to_str().ok())
        .filter(|s| !s.is_empty() && s.len() <= 128)
        .map(|s| s.to_string())
        .ok_or_else(|| {
            // 2001 MISSING_PARAM：契约里写接口缺幂等键就是 2001，不复用 2002。
            middleware::to_app_error(crate::auth::AuthError::MissingParam, &trace.0)
        })
}

async fn send_message(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<SendMessageRequest>,
) -> Result<Json<MessageResponse>, AppError> {
    let principal = require_cap(&headers, &trace, "send_messages")?;
    let op_id = idempotency_key(&headers, &trace)?;
    let mut conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;

    // 提及他人是单独能力：请求里带 at_users 就必须具备 mention_others。
    if !req.at_users.is_empty() && !middleware::allowed(&principal.role, "mention_others") {
        return Err(middleware::to_app_error(
            crate::auth::AuthError::Forbidden,
            &trace.0,
        ));
    }

    let send = chat_model::SendMessageRequest {
        op_id,
        conversation_id: FAMILY_CONVERSATION.to_string(),
        sender_id: principal.member_id.clone(),
        msg_type: "text".to_string(),
        text: req.content,
        reply_to: req.reply_to,
        mentions: req.at_users,
        attachment_ids: Vec::new(),
        client_created_at: chrono::Utc::now().to_rfc3339(),
    };
    let result = chat_service::send_message(&mut conn, &send)
        .map_err(|e| AppError::new(e.code(), &trace.0))?;

    // 发信者本人默认已读（自己发的消息不算未读）。
    let now = chrono::Utc::now().to_rfc3339();
    let id_ref = result.id.as_str();
    let read_map =
        chat_service::read_times(&conn, std::slice::from_ref(&id_ref), &principal.member_id)
            .map_err(|e| AppError::new(e.code(), &trace.0))?;
    let read_at = read_map.get(id_ref).cloned().or(Some(now));

    Ok(Json(MessageResponse {
        id: result.id,
        content: result.text,
        at_users: Vec::new(),
        reply_to: result.reply_to,
        sender_id: result.sender_id,
        created_at: result.created_at,
        read_at,
    }))
}

async fn list_messages(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Query(req): Query<ChatListRequest>,
) -> Result<Json<ChatListResponse>, AppError> {
    let principal = require_cap(&headers, &trace, "read_messages")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let limit = req.limit.unwrap_or(50).clamp(1, 200);
    let rows =
        chat_service::list_messages(&conn, FAMILY_CONVERSATION, req.cursor.as_deref(), limit)
            .map_err(|e| AppError::new(e.code(), &trace.0))?;

    let ids: Vec<&str> = rows.iter().map(|r| r.id.as_str()).collect();
    let read_map = chat_service::read_times(&conn, &ids, &principal.member_id)
        .map_err(|e| AppError::new(e.code(), &trace.0))?;
    let messages: Vec<MessageResponse> = rows
        .into_iter()
        .map(|row| {
            let read_at = read_map.get(&row.id).cloned();
            MessageResponse {
                id: row.id,
                content: row.text,
                at_users: Vec::new(),
                reply_to: row.reply_to,
                sender_id: row.sender_id,
                created_at: row.created_at,
                read_at,
            }
        })
        .collect();
    let next_cursor = messages.last().map(|m| m.created_at.clone());
    Ok(Json(ChatListResponse {
        messages,
        next_cursor,
    }))
}

async fn mark_read(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<MarkReadRequest>,
) -> Result<Json<MarkReadResponse>, AppError> {
    let principal = require_cap(&headers, &trace, "read_messages")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let mut marked = 0usize;
    for id in &req.message_ids {
        chat_service::mark_read(&conn, id, &principal.member_id, &now)
            .map_err(|e| AppError::new(e.code(), &trace.0))?;
        marked += 1;
    }
    Ok(Json(MarkReadResponse {
        marked_count: marked,
    }))
}

pub fn router() -> Router {
    Router::new()
        .route("/", post(send_message))
        .route("/", get(list_messages))
        .route("/read", post(mark_read))
}
