//! 文件夹路由：接 `modules/files` 内 folders 表操作。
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
    modules::files::FileError,
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct FolderCreateRequest {
    pub name: String,
    #[serde(default)]
    pub parent_id: Option<String>,
}

/// 内联文件夹行（无独立 module，由 files 模块操作）。
#[derive(Debug, serde::Serialize)]
pub struct FolderView {
    pub id: String,
    pub name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub parent_id: Option<String>,
    pub created_at: String,
}

fn folder_to_json(f: &FolderView) -> serde_json::Value {
    json!({
        "id": f.id,
        "name": f.name,
        "parentId": f.parent_id.clone(),
        "createdAt": f.created_at,
    })
}

fn map_db_error(_e: FileError) -> AppError {
    AppError::new(FileError::DbError.code(), "")
}

pub async fn list_folders(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_files")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let mut stmt = conn
        .prepare("SELECT id, parent_id, name FROM folders WHERE deleted_at IS NULL ORDER BY name")
        .map_err(|_| map_db_error(FileError::DbError))?;
    let rows: Vec<(String, Option<String>, String)> = stmt
        .query_map(rusqlite::params![], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, Option<String>>(1)?,
                row.get::<_, String>(2)?,
            ))
        })
        .map_err(|_| map_db_error(FileError::DbError))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| map_db_error(FileError::DbError))?;
    let folders: Vec<FolderView> = rows
        .into_iter()
        .map(|(id, parent_id, name)| FolderView {
            id,
            name,
            parent_id,
            created_at: chrono::Utc::now().to_rfc3339(),
        })
        .collect();
    Ok(Json(
        json!({ "folders": folders.iter().map(folder_to_json).collect::<Vec<_>>() }),
    ))
}

pub async fn create_folder(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<FolderCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "upload_files")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let folder_id = uuid::Uuid::new_v4().to_string();
    conn.execute(
        "INSERT INTO folders (id, parent_id, name, owner_id, version, created_at, updated_at) VALUES (?1, ?2, ?3, ?4, 1, ?5, ?5)",
        rusqlite::params![&folder_id, req.parent_id.as_deref(), &req.name, &p.member_id, &now],
    )
    .map_err(|_| map_db_error(FileError::DbError))?;
    Ok(Json(json!({
        "id": folder_id,
        "name": req.name,
        "parentId": req.parent_id,
        "createdAt": now,
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_folders))
        .route("/", post(create_folder))
}
