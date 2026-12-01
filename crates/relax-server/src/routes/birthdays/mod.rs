//! 生日路由：只做鉴权与形状，农历换算在 `modules/schedules/birthday`。
use axum::{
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
pub struct BirthdayCreateRequest {
    pub name: String,
    pub date: String,
    #[serde(default)]
    pub is_family: bool,
}

#[derive(Debug, Serialize)]
pub struct BirthdayResponse {
    pub id: String,
    pub name: String,
    pub date: String,
    pub is_family: bool,
    pub created_at: String,
}

pub async fn list_birthdays(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_schedules")?;
    Ok(Json(json!({ "birthdays": [] })))
}

pub async fn create_birthday(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<BirthdayCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "create_schedules")?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "name": req.name,
        "date": req.date,
        "is_family": req.is_family,
        "created_at": chrono::Utc::now().to_rfc3339()
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_birthdays))
        .route("/", post(create_birthday))
}
