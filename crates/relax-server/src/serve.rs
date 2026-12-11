//! serve 启动（手册 6.3 / 18.3 / 18.4）：TLS 终止在 relax serve，只加载私有 CA 签发的叶证书。
//! 默认仅回环地址；明文 HTTP 必须显式 --insecure-http 且只能绑 127.0.0.1。

use crate::state::AppState;
use axum_server::tls_rustls::RustlsConfig;
use rustls::ServerConfig;
use rustls_pemfile::{certs, pkcs8_private_keys};
use std::fs::File;
use std::io::BufReader;
use std::net::SocketAddr;
use std::path::Path;
use std::sync::Arc;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum ServeError {
    #[error("缺证书或密钥: {0}")]
    MissingCert(String),
    #[error("证书/密钥解析失败: {0}")]
    BadCert(String),
    #[error("绑定失败: {0}")]
    Bind(String),
}

/// 从 server.pem（叶证书）+ server.key（PKCS8）构造 rustls ServerConfig。
/// 不自定义验签器；服务端只提供证书链，客户端用内嵌 CA 校验（手册 6.3）。
pub fn tls_config(cert_path: &Path, key_path: &Path) -> Result<ServerConfig, ServeError> {
    // aws-lc-rs 与 ring 可能同时被传递启用，显式固定进程级 provider（幂等，重复调用返回 Err 可忽略）。
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    if !cert_path.is_file() {
        return Err(ServeError::MissingCert(format!(
            "证书不存在: {}",
            cert_path.display()
        )));
    }
    if !key_path.is_file() {
        return Err(ServeError::MissingCert(format!(
            "密钥不存在: {}",
            key_path.display()
        )));
    }
    let cert_file = File::open(cert_path).map_err(|e| ServeError::BadCert(e.to_string()))?;
    let certs: Vec<_> = certs(&mut BufReader::new(cert_file))
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| ServeError::BadCert(e.to_string()))?;
    if certs.is_empty() {
        return Err(ServeError::BadCert("server.pem 无有效证书".into()));
    }
    let key_file = File::open(key_path).map_err(|e| ServeError::BadCert(e.to_string()))?;
    let mut keys = pkcs8_private_keys(&mut BufReader::new(key_file))
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| ServeError::BadCert(e.to_string()))?;
    if keys.is_empty() {
        return Err(ServeError::BadCert("server.key 无 PKCS8 私钥".into()));
    }
    let key = keys.remove(0);
    ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(certs, rustls::pki_types::PrivateKeyDer::Pkcs8(key))
        .map_err(|e| ServeError::BadCert(e.to_string()))
}

/// 启动服务：tls=Some 走 HTTPS，否则要求 insecure 且仅回环。
pub async fn run(
    addr: SocketAddr,
    state: AppState,
    tls_paths: Option<(&Path, &Path)>,
    insecure: bool,
) -> Result<(), ServeError> {
    let app = crate::app::app(state.clone());
    match tls_paths {
        Some((cert, key)) => {
            let config = tls_config(cert, key)?;
            let rustls_config = RustlsConfig::from_config(Arc::new(config));
            // 运维台 lifecycle：绑定结果落 RUNTIME（真实监听地址）。
            crate::app::record_runtime(addr, true, cert);
            axum_server::bind_rustls(addr, rustls_config)
                .serve(app.into_make_service())
                .await
                .map_err(|e| ServeError::Bind(e.to_string()))
        }
        None if insecure => {
            if !addr.ip().is_loopback() {
                return Err(ServeError::Bind("--insecure-http 只能绑定回环地址".into()));
            }
            crate::app::record_runtime(addr, false, Path::new(""));
            axum_server::bind(addr)
                .serve(app.into_make_service())
                .await
                .map_err(|e| ServeError::Bind(e.to_string()))
        }
        None => Err(ServeError::MissingCert(
            "未指定 --cert/--key，且未开启 --insecure-http".into(),
        )),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{AppInfo, AppState};
    use std::time::Duration;

    #[test]
    fn missing_cert_paths_are_reported() {
        let err = tls_config(Path::new("/no/such/cert"), Path::new("/no/such/key")).unwrap_err();
        assert!(matches!(err, ServeError::MissingCert(_)));
    }

    /// 真握手：gen-cert 生成 → tls_config 加载 → bind_rustls 启动 → reqwest 带私有 CA 校验 GET。
    #[tokio::test]
    async fn tls_handshake_with_generated_ca() {
        let dir = tempfile::tempdir().unwrap();
        let hosts = vec!["localhost".to_string(), "127.0.0.1".to_string()];
        crate::cert::generate(dir.path(), &hosts, 30).unwrap();
        let cfg = tls_config(
            &dir.path().join("server.pem"),
            &dir.path().join("server.key"),
        )
        .unwrap();

        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        drop(listener);
        let addr: SocketAddr = format!("127.0.0.1:{port}").parse().unwrap();

        let state = AppState::new(AppInfo {
            version: "test".to_string(),
        });
        let app = crate::app::app(state);
        let rustls_config = RustlsConfig::from_config(Arc::new(cfg));
        let server = tokio::spawn(async move {
            let _ = axum_server::bind_rustls(addr, rustls_config)
                .serve(app.into_make_service())
                .await;
        });
        tokio::time::sleep(Duration::from_millis(200)).await;

        let ca_pem = std::fs::read(dir.path().join("ca.pem")).unwrap();
        let ca = reqwest::Certificate::from_pem(&ca_pem).unwrap();
        let client = reqwest::Client::builder()
            .add_root_certificate(ca)
            .build()
            .unwrap();
        let resp = client
            .get(format!("https://localhost:{port}/"))
            .send()
            .await;
        assert!(resp.is_ok(), "TLS 握手失败: {:?}", resp.err());
        server.abort();
    }
}
