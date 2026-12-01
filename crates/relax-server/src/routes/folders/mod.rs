//! 文件夹路由：只做鉴权与形状，业务在 `modules/files`。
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
pub struct FolderCreateRequest {
    pub name: String,
    pub parent_id: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct FolderResponse {
    pub id: String,
    pub name: String,
    pub parent_id: Option<String>,
    pub created_at: String,
}

pub async fn list_folders(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_files")?;
    Ok(Json(json!({ "folders": [] })))
}

pub async fn create_folder(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<FolderCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "upload_files")?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "name": req.name,
        "parent_id": req.parent_id,
        "created_at": chrono::Utc::now().to_rfc3339()
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_folders))
        .route("/", post(create_folder))
}
