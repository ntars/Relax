//! 新闻路由：只做鉴权与形状，抓取在 `jobs/news_fetch`，业务在 `modules/news`。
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
pub struct NewsCreateRequest {
    pub title: String,
    pub content: Option<String>,
    pub source_url: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct NewsResponse {
    pub id: String,
    pub title: String,
    pub content: Option<String>,
    pub source_url: Option<String>,
    pub created_at: String,
    pub state: String,
}

pub async fn list_news(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "read_news")?;
    Ok(Json(json!({ "news": [] })))
}

pub async fn create_news(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<NewsCreateRequest>,
) -> Result<Json<serde_json::Value>, AppError> {
    require_cap(&headers, &trace, "manage_news_sources")?;
    Ok(Json(json!({
        "id": Uuid::new_v4().to_string(),
        "title": req.title,
        "content": req.content,
        "source_url": req.source_url,
        "created_at": chrono::Utc::now().to_rfc3339(),
        "state": "unread"
    })))
}

pub fn router() -> Router {
    Router::new()
        .route("/", get(list_news))
        .route("/", post(create_news))
}
