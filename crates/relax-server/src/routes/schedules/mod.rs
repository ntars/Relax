//! 只做鉴权与形状，业务在对应 modules 目录。
use axum::{
    extract::Path,
    http::HeaderMap,
    routing::{get, post},
    Extension, Json, Router,
};
use serde::{Deserialize, Serialize};
use serde_json::json;
use uuid::Uuid;

use crate::{
    common::{AppError, TraceId},
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct ScheduleCreateRequest {
    pub title: String,
    pub description: Option<String>,
    #[serde(default)]
    pub is_all_day: bool,
    pub start_time: String,
    pub end_time: String,
    #[serde(default)]
    pub is_family: bool,
}

#[derive(Debug, Serialize)]
pub struct ScheduleResponse {
    pub id: String,
    pub title: String,
    pub description: Option<String>,
    pub is_all_day: bool,
    pub start_time: String,
    pub end_time: String,
    pub is_family: bool,
    pub created_at: String,
}

pub async fn list_schedules(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_schedules")?;
    Ok(Json(json!({ "schedules": [] })))
}

pub async fn create_schedule(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<ScheduleCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "create_schedules")?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "title": req.title,
        "description": req.description,
        "is_all_day": req.is_all_day,
        "start_time": req.start_time,
        "end_time": req.end_time,
        "is_family": req.is_family,
        "created_at": chrono::Utc::now().to_rfc3339(),
    })))
}

pub async fn update_schedule(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(_id): Path<String>,
    Json(_req): Json<ScheduleCreateRequest>,
) -> Result<&'static str, AppError> {
    require_cap(&headers, &trace, "edit_personal_schedule")?;
    Ok("updated")
}

pub async fn delete_schedule(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(_id): Path<String>,
) -> Result<&'static str, AppError> {
    require_cap(&headers, &trace, "edit_personal_schedule")?;
    Ok("deleted")
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_schedules))
        .route("/", post(create_schedule))
        .route("/:id", axum::routing::put(update_schedule))
        .route("/:id", axum::routing::delete(delete_schedule))
}
