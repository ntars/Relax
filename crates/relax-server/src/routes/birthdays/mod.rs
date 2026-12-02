//! 生日路由：接 `birthdays` 表真实 DB 查询与写入。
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
pub struct BirthdayCreateRequest {
    pub name: String,
    /// 日期字符串（YYYY-MM-DD）。
    pub date: String,
}

pub async fn list_birthdays(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "read_schedules")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 查所有生日，按 created_at 排序。date 是 SQLite 保留字，用 AS 别名绕过。
    let birthdays: Vec<(String, String, String, i64, String, String)> = conn
        .prepare(
            r#"SELECT id, name, "date" AS birthday_date, is_family, created_by, created_at
               FROM birthdays ORDER BY created_at"#,
        )
        .map_err(|_e| AppError::new(5001, &trace.0))?
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?, // id
                row.get::<_, String>(1)?, // name
                row.get::<_, String>(2)?, // birthday_date (from "date" AS)
                row.get::<_, i64>(3)?,    // is_family (0 or 1)
                row.get::<_, String>(4)?, // created_by
                row.get::<_, String>(5)?, // created_at
            ))
        })
        .map_err(|_e| AppError::new(5001, &trace.0))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_e| AppError::new(5001, &trace.0))?;
    let birthdays_json: Vec<serde_json::Value> = birthdays
        .into_iter()
        .map(|(id, name, date, is_family, created_by, created_at)| {
            json!({
                "id": id,
                "name": name,
                "date": date,
                "isFamily": is_family != 0,
                "createdBy": created_by,
                "createdAt": created_at,
            })
        })
        .collect();
    Ok(Json(json!({ "birthdays": birthdays_json })))
}

pub async fn create_birthday(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<BirthdayCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "create_schedules")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let birthday_id = uuid::Uuid::new_v4().to_string();
    conn.execute(
        "INSERT INTO birthdays (id, name, \"date\", is_family, created_by, created_at) VALUES (?1, ?2, ?3, 0, ?4, ?5)",
        rusqlite::params![&birthday_id, &req.name, &req.date, &p.member_id, &now],
    )
    .map_err(|_e| AppError::new(5001, &trace.0))?;
    Ok(Json(json!({
        "id": birthday_id,
        "name": req.name,
        "date": req.date,
        "isFamily": false,
        "createdAt": now,
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_birthdays))
        .route("/", post(create_birthday))
}
