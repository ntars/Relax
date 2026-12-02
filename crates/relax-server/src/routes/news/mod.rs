//! 新闻路由：接 `modules/news` 真实 DB 查询与写入。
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
    modules::news::NewsError,
    routes::require_cap,
};

#[derive(Debug, Deserialize)]
pub struct NewsCreateRequest {
    pub title: String,
    #[serde(default)]
    pub content: Option<String>,
    pub source_url: Option<String>,
}

fn map_db_error(_e: NewsError) -> AppError {
    AppError::new(NewsError::DbError.code(), "")
}

#[allow(clippy::type_complexity)]
pub async fn list_news(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    let p = require_cap(&headers, &trace, "read_news")?;
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    // 查每个 item 的阅读状态（当前成员），LEFT JOIN news_reads。
    let items_with_read: Vec<(String, String, String, Option<String>, Option<String>, String, Option<String>)> = conn
        .prepare(
            r#"SELECT ni.id, ni.title, ni.url, ni.summary, ni.published_at, ni.fetched_at, nr.state
               FROM news_items ni LEFT JOIN news_reads nr ON nr.news_item_id = ni.id AND nr.member_id = ?1
               ORDER BY ni.published_at DESC, ni.fetched_at DESC LIMIT 50"#,
        )
        .map_err(|_| map_db_error(NewsError::DbError))?
        .query_map(rusqlite::params![&p.member_id], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, Option<String>>(3)?,
                row.get::<_, Option<String>>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, Option<String>>(6)?,
            ))
        })
        .map_err(|_| map_db_error(NewsError::DbError))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| map_db_error(NewsError::DbError))?;
    let news: Vec<serde_json::Value> = items_with_read
        .into_iter()
        .map(
            |(id, title, url, _summary, published_at, fetched_at, state)| {
                let read_flag = state.as_deref() == Some("read");
                json!({
                    "id": id,
                    "title": title,
                    "sourceUrl": url.clone(),
                    "publishedAt": published_at.clone().or(Some(fetched_at)),
                    "state": state.clone().unwrap_or_else(|| "unread".to_string()),
                    "read": read_flag,
                })
            },
        )
        .collect();
    Ok(Json(json!({ "news": news })))
}

pub async fn create_news(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<NewsCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    let _p = require_cap(&headers, &trace, "manage_news_sources")?;
    // 新闻创建：插入 news_items 表。
    let conn = middleware::open_db().map_err(|e| AppError::new(e.code(), &trace.0))?;
    let now = chrono::Utc::now().to_rfc3339();
    let item_id = uuid::Uuid::new_v4().to_string();
    conn.execute(
        "INSERT INTO news_items (id, feed_id, title, url, summary, published_at, fetched_at) VALUES (?1, '', ?2, ?3, ?4, ?5, ?5)",
        rusqlite::params![&item_id, &req.title, req.source_url.as_deref(), req.content.as_deref(), &now],
    )
    .map_err(|_| map_db_error(NewsError::DbError))?;
    Ok(Json(json!({
        "id": item_id,
        "title": req.title,
        "sourceUrl": req.source_url,
        "publishedAt": now.clone(),
        "state": "unread",
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_news))
        .route("/", post(create_news))
}
