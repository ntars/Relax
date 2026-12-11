pub mod admin;
pub mod announcements;
pub mod auth;
pub mod birthdays;
pub mod chat;
pub mod devices;
pub mod files;
pub mod folders;
pub mod invites;
pub mod news;
pub mod photos;
pub mod routines;
pub mod schedules;
pub mod sse;
pub mod sync;

use crate::{
    auth::{middleware, AuthError},
    common::{envelope::ok_envelope, AppError, TraceId},
    state::AppState,
};
use axum::{extract::Extension, http::HeaderMap, routing::get, Json, Router};
use relax_contracts::Envelope;
use serde_json::{json, Value};

pub fn router(state: AppState) -> Router {
    let api_router = Router::new()
        .route("/health", get(health))
        .nest("/auth", auth::router())
        .nest("/devices", devices::router())
        .nest("/invites", invites::router())
        .nest("/chat", chat::router())
        .nest("/sync", sync::router())
        .merge(sse::router())
        .nest("/announcements", announcements::router())
        .nest("/birthdays", birthdays::router())
        .nest("/files", files::router())
        .nest("/folders", folders::router())
        .nest("/news", news::router())
        .nest("/photos", photos::router())
        .nest("/routines", routines::router())
        .nest("/schedules", schedules::router());

    let api_full = Router::new()
        .with_state(state.clone())
        .nest("/api/v1", api_router);

    let console = Router::new()
        .nest("/api/v1/admin", admin::router())
        .route("/admin", get(admin::ui))
        .route("/", get(admin::ui));

    api_full.merge(console)
}

/// 所有业务路由的公共前置：Bearer token → 会话校验 → 能力矩阵。
/// 判定只在 `middleware::allowed` 里做一次，handler 不写 `role ==`。
pub(crate) fn require_cap(
    headers: &HeaderMap,
    trace: &TraceId,
    capability: &str,
) -> Result<middleware::Principal, AppError> {
    let token = middleware::bearer_token(headers)
        .ok_or_else(|| middleware::to_app_error(AuthError::Unauthenticated, &trace.0))?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let principal = middleware::authenticate(&conn, &token)
        .map_err(|e| middleware::to_app_error(e, &trace.0))?;
    if !middleware::allowed(&principal.role, capability) {
        return Err(middleware::to_app_error(AuthError::Forbidden, &trace.0));
    }
    Ok(principal)
}

async fn health(Extension(trace): Extension<TraceId>) -> Json<Envelope<Value>> {
    Json(ok_envelope(
        json!({ "status": "ok", "service": "relax-server" }),
        &trace.0,
    ))
}
