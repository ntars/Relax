//! 相册路由：接 `files` 表真实 DB 查询与写入。
use axum::{
    http::HeaderMap,
    routing::{get, post},
    Extension, Json, Router,
};
use serde::Deserialize;
use serde_json::json;

use crate::{
    auth::middleware,
    common::{AppError, TraceId},
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct PhotoUploadRequest {
    pub name: String,
    #[serde(default)]
    pub size: i64,
    pub sha256: String,
}

pub async fn list_photos(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_photos")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 相册 = files 表所有记录（当前 schema 无 source 字段区分）。
    let photos: Vec<(String, String, i64, Option<String>, String, String)> = conn
        .prepare(
            r#"SELECT id, name, size, folder_id, sha256, created_at
               FROM files ORDER BY created_at DESC LIMIT 100"#,
        )
        .map_err(|_e| AppError::new(5001, &trace.0))?
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,         // id
                row.get::<_, String>(1)?,         // name
                row.get::<_, i64>(2)?,            // size
                row.get::<_, Option<String>>(3)?, // folder_id
                row.get::<_, String>(4)?,         // sha256
                row.get::<_, String>(5)?,         // created_at
            ))
        })
        .map_err(|_e| AppError::new(5001, &trace.0))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_e| AppError::new(5001, &trace.0))?;
    let photos_json: Vec<serde_json::Value> = photos
        .into_iter()
        .map(|(id, name, size, folder_id, sha256, created_at)| {
            json!({
                "id": id,
                "name": name,
                "size": size,
                "folderId": folder_id,
                "sha256": sha256,
                "createdAt": created_at,
            })
        })
        .collect();
    Ok(Json(json!({ "photos": photos_json })))
}

pub async fn upload_photo(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<PhotoUploadRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "upload_files")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let file_id = uuid::Uuid::new_v4().to_string();
    conn.execute(
        "INSERT INTO files (id, name, size, folder_id, sha256, created_by, created_at) VALUES (?1, ?2, ?3, NULL, ?4, ?5, ?6)",
        rusqlite::params![&file_id, &req.name, req.size, &req.sha256, &p.member_id, &now],
    )
    .map_err(|_e| AppError::new(5001, &trace.0))?;
    Ok(Json(json!({
        "id": file_id,
        "name": req.name,
        "size": req.size,
        "sha256": req.sha256,
        "createdAt": now,
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_photos))
        .route("/", post(upload_photo))
}
