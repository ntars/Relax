//! 运维台（一.1）接线测试：`/admin` 壳页、`/api/v1/admin/status` 角色矩阵与字段形状。
//! 复用 `AppState::new` 真实进程态；临时 DB 走 `RELAX_DB_PATH`（本文件所有 test 串行共享一个库）。

use axum::body::Body;
use axum::http::{Request, StatusCode};
use relax_server::{app, auth, AppInfo, AppState};
use rusqlite::Connection;
use serde_json::Value;
use tower::ServiceExt;

fn test_state() -> AppState {
    AppState::new(AppInfo {
        version: "1.0.0".to_string(),
    })
}

fn req(method: &str, uri: &str, token: Option<&str>) -> Request<Body> {
    let mut b = Request::builder().method(method).uri(uri);
    if let Some(t) = token {
        b = b.header("Authorization", format!("Bearer {t}"));
    }
    b.body(Body::empty()).unwrap()
}

async fn body_value(resp: axum::response::Response) -> Value {
    let bytes = axum::body::to_bytes(resp.into_body(), 1 << 20)
        .await
        .unwrap();
    serde_json::from_slice(&bytes).unwrap_or(Value::Null)
}

/// 临时库 + OWNER（enroll 流程）+ MEMBER（直插），返回 (dir, owner_token, member_token)。
fn seed() -> (tempfile::TempDir, String, String) {
    let dir = tempfile::tempdir().expect("tempdir");
    let db = dir.path().join("admin_console.db");
    std::env::set_var("RELAX_DB_PATH", &db);
    std::env::set_var(
        "RELAX_SECRET",
        "5102818617a9a6c4-0000-4000-8000-000000000000",
    );

    let mut conn = Connection::open(&db).expect("open");
    relax_server::migrate(&mut conn).expect("migrate");
    let cfg = auth::service::Config::new(b"authz-test-master-secret-32-bytes");
    let invite = auth::service::create_invite(&conn, "OWNER", 1, "2099-01-01T00:00:00Z", "system")
        .expect("invite");
    let pair = auth::service::enroll(
        &mut conn,
        &cfg,
        &invite,
        "运维台主人",
        "admin-password-123",
        "dev-admin",
        "测试设备",
    )
    .expect("enroll");
    let owner_token = pair.session_token;

    // MEMBER 走同一 enroll 流程（第二个邀请），token 是真实哈希过的会话。
    let invite2 =
        auth::service::create_invite(&conn, "MEMBER", 1, "2099-01-01T00:00:00Z", "system")
            .expect("invite2");
    let pair2 = auth::service::enroll(
        &mut conn,
        &cfg,
        &invite2,
        "普通成员",
        "member-password-123",
        "dev-mem",
        "成员设备",
    )
    .expect("enroll2");
    let member_token = pair2.session_token;
    (dir, owner_token, member_token)
}

/// RELAX_DB_PATH 进程级：同一文件内串行跑，避免换库竞态。
#[tokio::test]
async fn console_shell_and_status_matrix() {
    let (_dir, owner, member) = seed();
    let app = app(test_state());

    // 1) 壳页：无鉴权可开，内容含状态端点。
    let resp = app
        .clone()
        .oneshot(req("GET", "/admin", None))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = axum::body::to_bytes(resp.into_body(), 1 << 20)
        .await
        .unwrap();
    let text = String::from_utf8_lossy(&body);
    assert!(text.contains("Relax 运维台"));
    assert!(text.contains("/api/v1/admin/status"));

    // 2) 无 token：401 + 1001。
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/status", None))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    let v = body_value(resp).await;
    assert_eq!(
        v.pointer("/error/code").and_then(|c| c.as_u64()),
        Some(1001)
    );

    // 3) MEMBER：403 + 1006（manage_members 仅 OWNER/ADMIN）。
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/status", Some(&member)))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
    let v = body_value(resp).await;
    assert_eq!(
        v.pointer("/error/code").and_then(|c| c.as_u64()),
        Some(1006)
    );

    // 4) OWNER：200 + 新字段齐全（uptime/sse/lastError/quota）。
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/status", Some(&owner)))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v = body_value(resp).await;
    let s = &v["data"]["status"];
    assert_eq!(s["version"].as_str(), Some("1.0.0"));
    assert!(s.get("uptime_secs").is_some());
    assert!(s.get("sse_connections").is_some());
    assert!(s.get("last_error_code").is_some());
    assert!(s.get("quota_ok").is_some());
    assert!(v["data"]["quota"].get("used_bytes").is_some());

    // 5) 配置端点：无 token 401；OWNER 读到默认值（RELAX_CONFIG 指向空临时文件）。
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/config", None))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/config", Some(&owner)))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v = body_value(resp).await;
    let c = &v["data"]["config"];
    assert_eq!(c["listenHost"].as_str(), Some("127.0.0.1"));
    assert_eq!(c["listenPort"].as_u64(), Some(3000));
    assert!(v["data"]["effects"].as_array().is_some());

    // 6) 占用端点：MEMBER 403；OWNER 200 且 RSS 为正（测试进程自身有常驻集）。
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/usage", Some(&member)))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
    let resp = app
        .clone()
        .oneshot(req("GET", "/api/v1/admin/usage", Some(&owner)))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v = body_value(resp).await;
    assert!(v["data"]["rssMb"].as_u64().unwrap_or(0) > 0);
    assert!(v["data"]["diskFreeBytes"].as_u64().unwrap_or(0) > 0);
    assert!(v["data"].get("dbBytes").is_some());
    assert!(v["data"].get("backupUsedBytes").is_some());
}
