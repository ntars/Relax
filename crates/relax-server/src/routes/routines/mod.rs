//! 作息路由：接 `modules/routines` 真实 DB 查询与写入。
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
    modules::routines::RoutineError,
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct RoutineCreateRequest {
    pub title: String,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub is_family: bool,
}

fn map_db_error(_e: RoutineError) -> AppError {
    AppError::new(RoutineError::DbError.code(), "")
}

#[allow(clippy::type_complexity)]
pub async fn list_routines(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_routines")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 查所有作息（家庭 + 个人），按 kind 分组判断 overrides_family。
    let routines: Vec<(String, Option<String>, String, String, i64, i64, i64, bool, i64, String, String)> = conn
        .prepare(
            r#"SELECT id, member_id, title, kind, days_mask, start_minute, end_minute, active, version, created_at, updated_at
               FROM routines WHERE deleted_at IS NULL ORDER BY kind, member_id IS NULL, member_id"#,
        )
        .map_err(|_| map_db_error(RoutineError::DbError))?
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, Option<String>>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, bool>(7)?,
                row.get::<_, i64>(8)?,
                row.get::<_, String>(9)?,
                row.get::<_, String>(10)?,
            ))
        })
        .map_err(|_| map_db_error(RoutineError::DbError))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| map_db_error(RoutineError::DbError))?;
    // 按 kind 分组，判断哪些个人作息覆盖了家庭作息。
    let mut family_kinds: std::collections::HashSet<String> = std::collections::HashSet::new();
    let family_routines: Vec<(
        String,
        Option<String>,
        String,
        String,
        i64,
        i64,
        i64,
        bool,
        i64,
        String,
        String,
    )> = routines.iter().filter(|r| r.1.is_none()).cloned().collect();
    family_kinds.extend(family_routines.iter().map(|r| r.3.clone()));
    let routines_json: Vec<serde_json::Value> = routines
        .into_iter()
        .map(
            |(
                id,
                member_id,
                title,
                kind,
                days_mask,
                start_minute,
                end_minute,
                active,
                _version,
                created_at,
                _updated_at,
            )| {
                let is_family = member_id.is_none();
                let overrides_family = !is_family && family_kinds.contains(&kind);
                json!({
                    "id": id,
                    "title": title,
                    "kind": kind,
                    "daysMask": days_mask,
                    "startMinute": start_minute,
                    "endMinute": end_minute,
                    "active": active,
                    "isFamily": is_family,
                    "overridesFamily": overrides_family,
                    "createdAt": created_at,
                })
            },
        )
        .collect();
    Ok(Json(json!({ "routines": routines_json })))
}

pub async fn create_routine(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<RoutineCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(
        &headers,
        &trace,
        if req.is_family {
            "manage_family_routines"
        } else {
            "edit_personal_routine"
        },
    )?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let routine_id = uuid::Uuid::new_v4().to_string();
    // 作息表字段：id, member_id, title, kind, days_mask, start_minute, end_minute, active, version, created_at, updated_at
    let member_id: Option<String> = if req.is_family {
        None
    } else {
        Some(p.member_id)
    };
    conn.execute(
        "INSERT INTO routines (id, member_id, title, kind, days_mask, start_minute, end_minute, active, version, created_at, updated_at) VALUES (?1, ?2, ?3, 'daily', 63, 480, 1320, 1, 1, ?4, ?4)",
        rusqlite::params![&routine_id, member_id.as_deref(), &req.title, &now],
    )
    .map_err(|_| map_db_error(RoutineError::DbError))?;
    Ok(Json(json!({
        "id": routine_id,
        "title": req.title,
        "isFamily": req.is_family,
        "createdAt": now,
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_routines))
        .route("/", post(create_routine))
}
