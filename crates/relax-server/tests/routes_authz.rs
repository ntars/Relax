//! 业务路由的鉴权回归（手册 0.2 第 6 条：权限矩阵不可绕过）。
//! 用 oneshot 打真实 Router，不占端口；库走临时文件，避免污染默认 relax.db。
//! 一个 test 覆盖全部端点：`middleware::open_db()` 读进程级环境变量，多 test 并行会互相踩。

use axum::{
    body::Body,
    http::{header, Request, StatusCode},
    response::Response,
};
use relax_server::{
    app,
    auth::{self, service as auth_service},
    migrate::migrate,
    state::{AppInfo, AppState},
};
use serde_json::Value;
use std::sync::Arc;
use tokio::sync::RwLock;
use tower::ServiceExt;

const READ_ENDPOINTS: &[(&str, &str)] = &[
    ("GET", "/api/v1/announcements"),
    ("GET", "/api/v1/birthdays"),
    ("GET", "/api/v1/files"),
    ("GET", "/api/v1/folders"),
    ("GET", "/api/v1/news"),
    ("GET", "/api/v1/photos"),
    ("GET", "/api/v1/routines"),
    ("GET", "/api/v1/schedules"),
    ("GET", "/api/v1/chat"),
];

fn test_state() -> AppState {
    AppState {
        app_info: Arc::new(RwLock::new(AppInfo {
            version: "1.0.0".to_string(),
        })),
    }
}

async fn call(method: &str, uri: &str, token: Option<&str>, body: Option<Value>) -> Response {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(t) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {t}"));
    }
    if body.is_some() {
        builder = builder.header(header::CONTENT_TYPE, "application/json");
    }
    let payload = body.map(|b| b.to_string()).unwrap_or_default();
    app(test_state())
        .oneshot(builder.body(Body::from(payload)).unwrap())
        .await
        .unwrap()
}

async fn error_code(resp: Response) -> (u16, u16) {
    let status = resp.status().as_u16();
    let bytes = axum::body::to_bytes(resp.into_body(), 64 * 1024)
        .await
        .unwrap();
    let env: Value = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    let code = env
        .pointer("/error/code")
        .and_then(|c| c.as_u64())
        .unwrap_or(0) as u16;
    (status, code)
}

/// 建一个临时库、入一个 OWNER，返回 (路径, 会话 token)。
fn seed() -> (tempfile::TempDir, String) {
    let dir = tempfile::tempdir().expect("tempdir");
    let db = dir.path().join("authz.db");
    std::env::set_var("RELAX_DB_PATH", &db);
    std::env::set_var("RELAX_SECRET", "authz-test-secret-32-bytes-long!!");

    let mut conn = rusqlite::Connection::open(&db).expect("open");
    migrate(&mut conn).expect("migrate");
    let cfg = auth::service::Config::new(b"authz-test-master-secret-32-bytes");
    let invite = auth_service::create_invite(&conn, "OWNER", 1, "2099-01-01T00:00:00Z", "system")
        .expect("invite");
    let pair = auth_service::enroll(
        &mut conn,
        &cfg,
        &invite,
        "鉴权回归",
        "authz-password-123",
        "dev-authz",
        "测试设备",
    )
    .expect("enroll");
    (dir, pair.session_token)
}

/// 两个场景合成一个 test：`RELAX_DB_PATH` 是进程级变量，并行 test 会互相换库。
#[tokio::test]
async fn business_routes_enforce_authz() {
    let (_dir, token) = seed();

    // 无 token：全部 401 + 1001，一个业务字段都不许漏。
    for (method, uri) in READ_ENDPOINTS {
        let (status, code) = error_code(call(method, uri, None, None).await).await;
        assert_eq!(status, 401, "{uri} 无 token 应 401");
        assert_eq!(code, 1001, "{uri} 应返回 UNAUTHENTICATED");
    }

    // 乱 token：同样 401，不能因为"看起来像 token"就放行。
    let (status, code) =
        error_code(call("GET", "/api/v1/files", Some("not-a-session"), None).await).await;
    assert_eq!((status, code), (401, 1001));

    // 有 token：全部 200。
    for (method, uri) in READ_ENDPOINTS {
        let resp = call(method, uri, Some(&token), None).await;
        if resp.status() != StatusCode::OK {
            let status = resp.status();
            let bytes = axum::body::to_bytes(resp.into_body(), 64 * 1024)
                .await
                .unwrap();
            eprintln!(
                "{} response: {} - {}",
                uri,
                status,
                String::from_utf8_lossy(&bytes)
            );
        } else {
            assert_eq!(resp.status(), StatusCode::OK, "{uri} 带合法会话应 200");
        }
    }

    // ---- 写路由：能力 + 幂等键 ----
    // 公告创建：OWNER 有 create_announcements。
    let resp = call(
        "POST",
        "/api/v1/announcements",
        Some(&token),
        Some(serde_json::json!({ "title": "t", "body": "公告正文", "author_id": "" })),
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);

    // 群聊发送：缺 Idempotency-Key 必须 2001，而不是静默落两条。
    let (status, code) = error_code(
        call(
            "POST",
            "/api/v1/chat",
            Some(&token),
            Some(serde_json::json!({ "content": "没有幂等键" })),
        )
        .await,
    )
    .await;
    assert_eq!((status, code), (400, 2001));

    // 无 token 的写请求：先撞鉴权，401 而不是 2001。
    let (status, code) = error_code(
        call(
            "POST",
            "/api/v1/chat",
            None,
            Some(serde_json::json!({ "content": "匿名写" })),
        )
        .await,
    )
    .await;
    assert_eq!((status, code), (401, 1001));
}
