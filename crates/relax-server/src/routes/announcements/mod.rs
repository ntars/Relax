//! 公告路由：鉴权 → 业务（`modules/announcements`）→ 契约形状。
//! 数据一律来自 DB，不再返回空数组；形状按公告屏的解析键给（`read`/`createdAt` 等）。
use axum::{
    extract::Path,
    http::HeaderMap,
    routing::{get, post, put},
    Extension, Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::{
    auth::middleware,
    common::{AppError, TraceId},
    modules::announcements::{
        model::{CreateAnnouncementRequest, UpdateAnnouncementRequest},
        service,
    },
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct ListQuery {
    #[serde(default)]
    pub since: Option<String>,
    #[serde(default)]
    pub limit: Option<i64>,
}

/// 服务端行的形状适配：公告屏读 `read`（bool）与 `createdAt`/`attachmentIds`。
fn to_json(view: &crate::modules::announcements::model::AnnouncementView) -> Value {
    let a = &view.announcement;
    json!({
        "id": a.id,
        "title": a.title,
        "body": a.body,
        "pinned": a.pinned,
        "read": view.read_at.is_some(),
        "createdAt": a.created_at,
        "updatedAt": a.updated_at,
        "expiresAt": a.expires_at,
        "attachmentIds": a.attachment_ids,
        "authorId": a.author_id,
        "version": a.version,
    })
}

fn map_err(e: crate::modules::announcements::AnnouncementError, trace: &TraceId) -> AppError {
    AppError::new(service::error_code(&e), &trace.0)
}

pub async fn list_announcements(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    axum::extract::Query(q): axum::extract::Query<ListQuery>,
) -> Result<Json<Value>, AppError> {
    let p = require_cap(&headers, &trace, "read_announcements")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let rows = service::list(&conn, &p.member_id, q.since.as_deref(), q.limit)
        .map_err(|e| map_err(e, &trace))?;
    Ok(Json(json!({
        "announcements": rows.iter().map(to_json).collect::<Vec<_>>()
    })))
}

pub async fn create_announcement(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<CreateAnnouncementRequest>,
) -> Result<Json<Value>, AppError> {
    let p = require_cap(&headers, &trace, "create_announcements")?;
    let mut conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    // author 只能是自己：请求体里的 author_id 一律被会话覆盖，防止冒名发公告。
    let mut req = req;
    req.author_id = p.member_id.clone();
    let now = chrono::Utc::now().to_rfc3339();
    let created =
        service::create(&mut conn, &req, &p.role, &now).map_err(|e| map_err(e, &trace))?;
    Ok(Json(json!({
        "id": created.id,
        "title": created.title,
        "body": created.body,
        "pinned": created.pinned,
        "read": false,
        "createdAt": created.created_at,
        "attachmentIds": created.attachment_ids,
    })))
}

pub async fn update_announcement(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(id): Path<String>,
    Json(mut req): Json<UpdateAnnouncementRequest>,
) -> Result<Json<Value>, AppError> {
    require_cap(&headers, &trace, "edit_announcements")?;
    let mut conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    req.id = id;
    let now = chrono::Utc::now().to_rfc3339();
    let updated = service::update(&mut conn, &req, &now).map_err(|e| map_err(e, &trace))?;
    Ok(Json(json!({
        "id": updated.id,
        "title": updated.title,
        "body": updated.body,
        "pinned": updated.pinned,
        "createdAt": updated.created_at,
        "version": updated.version,
    })))
}

pub async fn delete_announcement(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>, AppError> {
    require_cap(&headers, &trace, "delete_announcements")?;
    let mut conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    service::soft_delete(&mut conn, &id, &now).map_err(|e| map_err(e, &trace))?;
    Ok(Json(json!({ "id": id, "deleted": true })))
}

pub async fn mark_read(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>, AppError> {
    let p = require_cap(&headers, &trace, "read_announcements")?;
    let mut conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    service::mark_read(&mut conn, &id, &p.member_id, &now).map_err(|e| map_err(e, &trace))?;
    Ok(Json(json!({ "id": id, "read": true })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_announcements))
        .route("/", post(create_announcement))
        .route("/:id", put(update_announcement))
        .route("/:id", axum::routing::delete(delete_announcement))
        .route("/:id/read", post(mark_read))
}
