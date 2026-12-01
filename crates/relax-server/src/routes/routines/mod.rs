//! 只做鉴权与形状，业务在对应 modules 目录。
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
pub struct RoutineCreateRequest {
    pub title: String,
    pub description: Option<String>,
    #[serde(default)]
    pub is_family: bool,
}

#[derive(Debug, Serialize)]
pub struct RoutineResponse {
    pub id: String,
    pub title: String,
    pub description: Option<String>,
    pub is_family: bool,
    pub created_at: String,
}

pub async fn list_routines(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_routines")?;
    Ok(Json(json!({ "routines": [] })))
}

pub async fn create_routine(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<RoutineCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    // 家庭作息要 manage_family_routines，个人作息要 edit_personal_routine；
    // 这里按请求体的 isFamily 分流，避免用一个宽能力盖住两件事。
    let cap = if req.is_family {
        "manage_family_routines"
    } else {
        "edit_personal_routine"
    };
    require_cap(&headers, &trace, cap)?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "title": req.title,
        "description": req.description,
        "is_family": req.is_family,
        "created_at": chrono::Utc::now().to_rfc3339(),
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_routines))
        .route("/", post(create_routine))
}
