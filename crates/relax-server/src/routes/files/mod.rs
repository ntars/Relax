//! 文件路由：只做鉴权与形状，业务在 `modules/files`（落盘路径由服务端生成）。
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
pub struct FileUploadRequest {
    pub name: String,
    pub size: i64,
    pub folder_id: Option<String>,
    pub sha256: String,
}

#[derive(Debug, Serialize)]
pub struct FileResponse {
    pub id: String,
    pub name: String,
    pub size: i64,
    pub folder_id: Option<String>,
    pub sha256: String,
    pub created_at: String,
}

pub async fn list_files(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_files")?;
    Ok(Json(json!({ "files": [] })))
}

pub async fn upload_file(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<FileUploadRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "upload_files")?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "name": req.name,
        "size": req.size,
        "folder_id": req.folder_id,
        "sha256": req.sha256,
        "created_at": chrono::Utc::now().to_rfc3339(),
    })))
}

pub async fn download_file(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(_id): Path<String>,
) -> Result<&'static str, AppError> {
    require_cap(&headers, &trace, "read_files")?;
    Ok("download")
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_files))
        .route("/", post(upload_file))
        .route("/:id", get(download_file))
}
