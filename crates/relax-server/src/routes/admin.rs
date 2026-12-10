//! 管理控制台接线（手册 5.10）：`/api/v1/admin/{status,config}` + 顶层 `/admin` 极简 UI。
//! 页面是纯壳（无数据）；数据接口一律要 OWNER/ADMIN 会话，配置仅 OWNER（edit_system_config）。

use axum::{extract::Extension, http::HeaderMap, response::Html, routing::get, Json, Router};
use relax_contracts::Envelope;
use serde_json::{json, Value};

use crate::{
    auth::middleware,
    common::{envelope::ok_envelope, AppError, TraceId},
    modules::admin::{self, SystemConfig},
};

/// 内嵌的单页控制台（无外部依赖，TLS 下同源调用 API）。
pub const ADMIN_HTML: &str = include_str!("../../assets/admin.html");

/// 极简控制台首页（GET / 与 /admin 共用）。
pub async fn ui() -> Html<&'static str> {
    Html(ADMIN_HTML)
}

/// `/api/v1/admin` 子路由。
pub fn router() -> Router {
    Router::new()
        .route("/status", get(status))
        .route("/config", get(get_config).put(put_config))
}

fn admin_err(e: admin::AdminError, trace: &str) -> AppError {
    AppError::new(e.code(), trace)
}

/// GET /admin/status：版本 / schema / 成员 / 文件 / 审计 / 用量与配额。
async fn status(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<Envelope<Value>>, AppError> {
    // 与 admin::status 内角色判定一致：OWNER / ADMIN 可看。
    let principal = super::require_cap(&headers, &trace, "manage_members")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let report = admin::status(&conn, &principal.role, env!("CARGO_PKG_VERSION"))
        .map_err(|e| admin_err(e, &trace.0))?;
    let quota = admin::quota(&conn).map_err(|e| admin_err(e, &trace.0))?;
    Ok(Json(ok_envelope(
        json!({ "status": report, "quota": quota }),
        &trace.0,
    )))
}

/// GET /admin/config：读取系统基础配置（仅 OWNER）。
async fn get_config(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "edit_system_config")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let cfg = admin::read_config(&conn).map_err(|e| admin_err(e, &trace.0))?;
    Ok(Json(ok_envelope(json!(cfg), &trace.0)))
}

/// PUT /admin/config：写入系统基础配置（仅 OWNER，越界归 2002）。
async fn put_config(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<SystemConfig>,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "edit_system_config")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let cfg = admin::write_config(&conn, req).map_err(|e| admin_err(e, &trace.0))?;
    Ok(Json(ok_envelope(json!(cfg), &trace.0)))
}
