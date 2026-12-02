//! 文件路由：接 `files` 表真实 DB 查询与写入。
use axum::{
    extract::Path,
    http::HeaderMap,
    routing::{get, post},
    Extension, Json, Router,
};
use rusqlite::OptionalExtension;
use serde::Deserialize;
use serde_json::json;

use crate::{
    auth::middleware,
    common::{AppError, TraceId},
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct FileUploadRequest {
    pub name: String,
    #[serde(default)]
    pub size: i64,
    pub folder_id: Option<String>,
    pub sha256: String,
}

pub async fn list_files(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_files")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 查所有文件，按 created_at 排序。
    let files: Vec<(String, String, i64, Option<String>, String, String)> = conn
        .prepare(
            r#"SELECT id, name, size, folder_id, sha256, created_at
               FROM files ORDER BY created_at"#,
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
    let files_json: Vec<serde_json::Value> = files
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
    Ok(Json(json!({ "files": files_json })))
}

pub async fn upload_file(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<FileUploadRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "upload_files")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let file_id = uuid::Uuid::new_v4().to_string();
    conn.execute(
        "INSERT INTO files (id, name, size, folder_id, sha256, created_by, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
        rusqlite::params![&file_id, &req.name, req.size, req.folder_id.as_deref(), &req.sha256, &p.member_id, &now],
    )
    .map_err(|_e| AppError::new(5001, &trace.0))?;
    Ok(Json(json!({
        "id": file_id,
        "name": req.name,
        "size": req.size,
        "folderId": req.folder_id,
        "sha256": req.sha256,
        "createdAt": now,
    })))
}

pub async fn download_file(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(file_id): Path<String>,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_files")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 查文件信息（用于返回下载元数据）。
    let file: Option<(String, String, i64)> = conn
        .query_row(
            "SELECT id, name, size FROM files WHERE id = ?1",
            rusqlite::params![&file_id],
            |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                ))
            },
        )
        .optional()
        .map_err(|_e| AppError::new(5001, &trace.0))?;
    match file {
        Some((id, name, size)) => Ok(Json(json!({
            "id": id,
            "name": name,
            "size": size,
        }))),
        None => Ok(Json(json!({ "error": "file not found" }))),
    }
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_files))
        .route("/", post(upload_file))
        .route("/:id", get(download_file))
}
