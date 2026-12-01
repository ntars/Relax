//! 相册路由：只做鉴权与形状，业务与缩略图在 `modules/files` + `jobs/thumbnail`。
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
pub struct PhotoUploadRequest {
    pub name: String,
    pub size: i64,
    pub sha256: String,
    pub capture_time: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct PhotoResponse {
    pub id: String,
    pub name: String,
    pub size: i64,
    pub sha256: String,
    pub capture_time: Option<String>,
    pub created_at: String,
}

pub async fn list_photos(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_photos")?;
    Ok(Json(json!({ "photos": [] })))
}

pub async fn upload_photo(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<PhotoUploadRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    // 相册上传与文件上传同一能力：没有 upload_files 就不能往家里塞二进制。
    require_cap(&headers, &trace, "upload_files")?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "name": req.name,
        "size": req.size,
        "sha256": req.sha256,
        "capture_time": req.capture_time,
        "created_at": chrono::Utc::now().to_rfc3339(),
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_photos))
        .route("/", post(upload_photo))
}
