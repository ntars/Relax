//! 管理控制台接线（手册 5.10）：`/api/v1/admin/{status,config}` + 顶层 `/admin` 极简 UI。
//! 页面是纯壳（无数据）；数据接口一律要 OWNER/ADMIN 会话，配置仅 OWNER（edit_system_config）。

use axum::{
    extract::{Extension, State},
    http::HeaderMap,
    response::Html,
    routing::get,
    Json, Router,
};
use relax_contracts::Envelope;
use serde_json::{json, Value};

use crate::{
    auth::middleware,
    common::{envelope::ok_envelope, AppError, TraceId},
    modules::admin as admin_mod,
    state::AppState,
};

/// 内嵌的单页控制台（无外部依赖，TLS 下同源调用 API）。
pub const ADMIN_HTML: &str = include_str!("../../assets/admin.html");

/// 极简控制台首页（GET / 与 /admin 共用）。
pub async fn ui() -> Html<&'static str> {
    Html(ADMIN_HTML)
}

/// `/api/v1/admin` 子路由（status + usage + config；config 仅 OWNER）。
pub fn router() -> Router {
    Router::new()
        .route("/status", get(status))
        .route("/usage", get(usage))
        .route("/logs", get(logs))
        .route("/lifecycle", get(lifecycle_get).post(lifecycle_post))
        .route("/config", get(get_config).put(put_config))
        .with_state(AppState::for_testing())
}

fn admin_err(e: admin_mod::AdminError, trace: &str) -> AppError {
    AppError::new(e.code(), trace)
}

/// GET /admin/status：版本 / schema / 成员 / 文件 / 审计 / 用量与配额 + 运行时长 / SSE 连接数 / 最近错误码。
async fn status(
    State(state): State<AppState>,
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<Envelope<Value>>, AppError> {
    // 与 admin_mod::status 内角色判定一致：OWNER / ADMIN 可看。
    let principal = super::require_cap(&headers, &trace, "manage_members")?;
    let conn = middleware::open_db().map_err(|e| middleware::to_app_error(e, &trace.0))?;
    let mut report = admin_mod::status(&conn, &principal.role, env!("CARGO_PKG_VERSION"))
        .map_err(|e| admin_err(e, &trace.0))?;
    report.uptime_secs = state.uptime_secs();
    report.sse_connections = state.connections.len().await;
    report.last_error_code = state.last_error.take();
    let quota = admin_mod::quota(&conn).map_err(|e| admin_err(e, &trace.0))?;
    Ok(Json(ok_envelope(
        json!({ "status": report, "quota": quota }),
        &trace.0,
    )))
}

// GET /admin/config 与 PUT /admin/config 的服务端实现（`read_config`/`write_config` + `SystemConfig`）
// 尚未落库（一.1 #5），本轮运维台先接 status；页面里的配置卡片在后端补齐前显示「未接线」。

/// GET /admin/config：读取系统基础配置（仅 OWNER）；secret 字段脱敏回显 ***。
async fn get_config(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "edit_system_config")?;
    let cfg = admin_mod::read_config().map_err(|e| admin_err(e, &trace.0))?;
    let effects: Vec<&str> = admin_mod::SystemConfig::effect_map()
        .iter()
        .map(|(_, e)| *e)
        .collect();
    Ok(Json(ok_envelope(
        json!({ "config": cfg, "effects": effects }),
        &trace.0,
    )))
}

/// PUT /admin/config：写入系统基础配置（仅 OWNER，越界归 5001 的 DB_ERROR 口径）。
async fn put_config(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(req): Json<admin_mod::SystemConfig>,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "edit_system_config")?;
    let cfg = admin_mod::write_config(req).map_err(|e| admin_err(e, &trace.0))?;
    Ok(Json(ok_envelope(json!(cfg), &trace.0)))
}

/// 运维台路径口径：与 bin/serve 一致（RELAX_* 可覆盖，默认 ~/relax/...）。
fn admin_paths() -> (std::path::PathBuf, std::path::PathBuf, std::path::PathBuf) {
    let home = std::path::PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| ".".to_string()));
    let db = std::env::var("RELAX_DB_PATH")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|_| home.join("relax").join("data").join("relax.db"));
    let backup = std::env::var("RELAX_BACKUP_DIR")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|_| home.join("relax").join("backups"));
    let data_dir = db.parent().map(|p| p.to_path_buf()).unwrap_or_default();
    (db, data_dir, backup)
}

/// GET /admin/usage：RSS（进程常驻集）/ DB 大小 / 磁盘余量 / 备份盘占用（OWNER/ADMIN）。
async fn usage(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "manage_members")?;
    let (db, data_dir, backup_dir) = admin_paths();
    let report = admin_mod::usage(&db, &data_dir, &backup_dir);
    Ok(Json(ok_envelope(json!(report), &trace.0)))
}

/// GET /admin/logs：环形缓冲查询（OWNER/ADMIN）。
/// 查询参数：`level`（TRACE/DEBUG/INFO/WARN/ERROR）、`keyword`、`limit`（默认 100，上限 4096）、
/// `since`（RFC3339，只取该时刻之后）；`tail=1` 改 SSE 流（2s 轮询缓冲快照，id 单调）。
async fn logs(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    query: axum::extract::Query<std::collections::HashMap<String, String>>,
) -> Result<axum::response::Response, AppError> {
    let _ = super::require_cap(&headers, &trace, "manage_members")?;
    let level = query.get("level").and_then(|v| v.parse::<tracing::Level>().ok());
    let level_str = level
        .map(|l| l.to_string())
        .or_else(|| query.get("level").cloned());
    let keyword = query.get("keyword").cloned();
    let since = query.get("since").cloned();
    let limit = query
        .get("limit")
        .and_then(|v| v.parse::<usize>().ok())
        .unwrap_or(100)
        .min(4096);

    let entries: Vec<serde_json::Value> = crate::common::RING
        .latest(limit, level_str.as_deref(), keyword.as_deref())
        .into_iter()
        .filter(|e| match &since {
            Some(s) => e.time.as_str() >= s.as_str(),
            None => true,
        })
        .map(|e| {
            {
                "id": e.id,
                "level": e.level,
                "time": e.time,
                "target": e.target,
                "message": e.message,
            }
        })
        .collect();

    if query
        .get("tail")
        .map(|v| v == "1" || v == "true")
        .unwrap_or(false)
    {
        // SSE 尾随：流式发缓冲快照（客户端 EventSource 轮询语义）。
        // axum 0.7 无 sse 特性，退化为 text/event-stream 手动拼装。
        use axum::http::{header, StatusCode};
        use axum::response::{IntoResponse, Response};
        let stream = async_stream::stream! {
            // 首包全量；之后每 2s 发缓冲快照（客户端按 id 去重增量）。
            let mut data = entries.clone();
            yield format!("data: {}\n\n", serde_json::to_string(&data).unwrap_or_default());
            loop {
                tokio::time::sleep(std::time::Duration::from_secs(2)).await;
                let snap = crate::common::RING
                    .latest(200, level_str.as_deref(), keyword.as_deref())
                    .into_iter()
                    .map(|e| {
                        {
                            "id": e.id,
                            "level": e.level,
                            "time": e.time,
                            "target": e.target,
                            "message": e.message,
                        }
                    })
                    .collect::<Vec<_>>();
                data = snap;
                yield format!("data: {}\n\n", serde_json::to_string(&data).unwrap_or_default());
            }
        };
        let body = axum::body::Body::from_stream(stream);
        let mut resp = Response::new(body);
        *resp.status_mut() = StatusCode::OK;
        resp.headers_mut().insert(
            header::CONTENT_TYPE,
            "text/event-stream".parse().unwrap(),
        );
        resp.headers_mut().insert(
            header::CACHE_CONTROL,
            "no-cache".parse().unwrap(),
        );
        resp.headers_mut().insert(
            header::CONNECTION,
            "keep-alive".parse().unwrap(),
        );
        return Ok(resp);
    }

    // 普通 JSON 数组响应。
    let body = axum::Json(ok_envelope(
        {
            "entries": entries,
            "count": entries.len(),
        },
        &trace.0,
    ));
    Ok(body.into_response())
}

/// GET /admin/lifecycle：监听/证书/隧道/自启 四状态（OWNER/ADMIN）。
async fn lifecycle_get(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "manage_members")?;
    let report = crate::sysinfo::lifecycle_report();
    Ok(Json(ok_envelope(json!(report), &trace.0)))
}

/// POST /admin/lifecycle：动作 stop（优雅停自身）/ restart / autostart（仅 OWNER）。
/// stop 直接 SIGTERM 本进程 pid（relax serve 收到后 axum_server 排空连接退出）；
/// restart = 先 spawn 自身 serve 再 SIGTERM。autostart 走平台 launchd/systemd（Win no-op）。
async fn lifecycle_post(
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
    Json(body): Json<Value>,
) -> Result<Json<Envelope<Value>>, AppError> {
    let _ = super::require_cap(&headers, &trace, "edit_system_config")?;
    let action = body
        .get("action")
        .and_then(|a| a.as_str())
        .unwrap_or("")
        .to_string();
    if !matches!(action.as_str(), "stop" | "restart" | "autostart") {
        return Err(middleware::to_app_error(
            crate::auth::AuthError::InvalidParam,
            &trace.0,
        ));
    }
    let enable = body
        .get("enable")
        .and_then(|e| e.as_bool())
        .unwrap_or(true);
    let action_name = action.clone();
    // 动作在后台执行，响应立刻返回（stop 后进程即退出，不能等动作完成）。
    tokio::spawn(async move {
        match action_name.as_str() {
            "stop" => {
                unsafe {
                    libc::kill(std::process::id() as i32, libc::SIGTERM);
                }
            }
            "restart" => {
                if let Ok(exe) = std::env::current_exe() {
                    let _ = std::process::Command::new(exe)
                        .arg("serve")
                        .spawn();
                }
                unsafe {
                    libc::kill(std::process::id() as i32, libc::SIGTERM);
                }
            }
            "autostart" => {
                let _ = crate::sysinfo::set_autostart(enable);
            }
            _ => {}
        }
    });
    let action_reply = body
        .get("action")
        .and_then(|a| a.as_str())
        .unwrap_or("")
        .to_string();
    Ok(Json(ok_envelope(
        json!({ "ok": true, "action": action_reply }),
        &trace.0,
    )))
}
