//! 日程路由：接 `schedules` 表真实 DB 查询与写入。
use axum::{
    extract::Path,
    http::HeaderMap,
    routing::{delete, get, post, put},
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
pub struct ScheduleCreateRequest {
    pub title: String,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub starts_at: Option<String>,
    #[serde(default)]
    pub ends_at: Option<String>,
}

#[allow(clippy::type_complexity)]
pub async fn list_schedules(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_schedules")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 查所有日程，按 created_at 排序。匹配迁移 schema：id, creator_id, title, description, starts_at, ends_at, all_day, rrule, kind, lunar, lunar_month, lunar_day, leap_month, members_json, reminder_offsets_json, version, created_at, updated_at, deleted_at
    let schedules: Vec<(String, String, String, Option<String>, Option<String>, Option<String>, i32, Option<String>, String, i32, Option<i32>, Option<i32>, i32, String, String, i32, String, String, Option<String>)> = conn
        .prepare(
            r#"SELECT id, creator_id, title, description, starts_at, ends_at, all_day, rrule, kind, lunar, lunar_month, lunar_day, leap_month, members_json, reminder_offsets_json, version, created_at, updated_at, deleted_at
               FROM schedules ORDER BY created_at"#,
        )
        .map_err(|_e| AppError::new(5001, &trace.0))?
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,   // id
                row.get::<_, String>(1)?,   // creator_id
                row.get::<_, String>(2)?,   // title
                row.get::<_, Option<String>>(3)?,  // description
                row.get::<_, Option<String>>(4)?,  // starts_at
                row.get::<_, Option<String>>(5)?,  // ends_at
                row.get::<_, i32>(6)?,      // all_day (0 or 1)
                row.get::<_, Option<String>>(7)?,  // rrule
                row.get::<_, String>(8)?,   // kind
                row.get::<_, i32>(9)?,      // lunar (0 or 1)
                row.get::<_, Option<i32>>(10)?,  // lunar_month
                row.get::<_, Option<i32>>(11)?,  // lunar_day
                row.get::<_, i32>(12)?,     // leap_month
                row.get::<_, String>(13)?,  // members_json
                row.get::<_, String>(14)?,  // reminder_offsets_json
                row.get::<_, i32>(15)?,     // version
                row.get::<_, String>(16)?,  // created_at
                row.get::<_, String>(17)?,  // updated_at
                row.get::<_, Option<String>>(18)?,  // deleted_at
            ))
        })
        .map_err(|_e| AppError::new(5001, &trace.0))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_e| AppError::new(5001, &trace.0))?;
    let schedules_json: Vec<serde_json::Value> = schedules
        .into_iter()
        .map(
            |(
                id,
                creator_id,
                title,
                description,
                starts_at,
                ends_at,
                all_day,
                rrule,
                kind,
                lunar,
                lunar_month,
                lunar_day,
                leap_month,
                members_json,
                reminder_offsets_json,
                version,
                created_at,
                updated_at,
                deleted_at,
            )| {
                json!({
                    "id": id,
                    "creatorId": creator_id,
                    "title": title,
                    "description": description,
                    "startsAt": starts_at,
                    "endsAt": ends_at,
                    "allDay": all_day != 0,
                    "rrule": rrule,
                    "kind": kind,
                    "lunar": lunar != 0,
                    "lunarMonth": lunar_month,
                    "lunarDay": lunar_day,
                    "leapMonth": leap_month,
                    "membersJson": members_json,
                    "reminderOffsetsJson": reminder_offsets_json,
                    "version": version,
                    "createdAt": created_at,
                    "updatedAt": updated_at,
                    "deletedAt": deleted_at,
                })
            },
        )
        .collect();
    Ok(Json(json!({ "schedules": schedules_json })))
}

pub async fn create_schedule(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<ScheduleCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "create_schedules")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let schedule_id = uuid::Uuid::new_v4().to_string();
    conn.execute(
        "INSERT INTO schedules (id, creator_id, title, description, starts_at, ends_at, all_day, rrule, kind, lunar, lunar_month, lunar_day, leap_month, members_json, reminder_offsets_json, version, created_at, updated_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, 0, NULL, 'event', 0, NULL, NULL, 0, '[]', '[0]', 1, ?7, ?7)",
        rusqlite::params![&schedule_id, &p.member_id, &req.title, req.description.as_deref(), req.starts_at.as_deref(), req.ends_at.as_deref(), &now],
    )
    .map_err(|_e| AppError::new(5001, &trace.0))?;
    Ok(Json(json!({
        "id": schedule_id,
        "title": req.title,
        "createdAt": now,
    })))
}

pub async fn update_schedule(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(schedule_id): Path<String>,
    Json(req): Json<ScheduleCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "edit_personal_schedule")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let rows_affected = conn.execute(
        "UPDATE schedules SET title = ?3, description = ?4, starts_at = ?5, ends_at = ?6, updated_at = ?7 WHERE id = ?1 AND creator_id = ?2",
        rusqlite::params![&schedule_id, &p.member_id, &req.title, req.description.as_deref(), req.starts_at.as_deref(), req.ends_at.as_deref(), &now],
    )
    .map_err(|_e| AppError::new(5001, &trace.0))?;
    if rows_affected == 0 {
        return Ok(Json(json!({ "error": "schedule not found" })));
    }
    Ok(Json(json!({ "id": schedule_id, "updated": true })))
}

pub async fn delete_schedule(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Path(schedule_id): Path<String>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "edit_personal_schedule")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let rows_affected = conn
        .execute(
            "UPDATE schedules SET deleted_at = ?2 WHERE id = ?1 AND creator_id = ?3",
            rusqlite::params![&schedule_id, &now, &p.member_id],
        )
        .map_err(|_e| AppError::new(5001, &trace.0))?;
    if rows_affected == 0 {
        return Ok(Json(json!({ "error": "schedule not found" })));
    }
    Ok(Json(json!({ "id": schedule_id, "deleted": true })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_schedules))
        .route("/", post(create_schedule))
        .route("/:id", put(update_schedule))
        .route("/:id", delete(delete_schedule))
}
