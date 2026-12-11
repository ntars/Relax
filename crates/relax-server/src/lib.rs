//! Relax Server - 服务端逻辑

pub mod app;
pub mod auth;
pub mod cert;
pub mod common;
pub mod doctor;
pub mod jobs;
pub mod middleware;
pub mod migrate;
pub mod modules;
pub mod realtime;
pub mod routes;
pub mod serve;
pub mod state;
pub mod sysinfo;

pub use app::app;
pub use common::{err_envelope, ok_envelope, AppError, TraceId};
pub use migrate::{checksum, migrate, schema_version, MigrateError, MigrateOutcome};
pub use routes::router;
pub use serve::ServeError;
pub use state::{AppInfo, AppState};

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn public_api_exposed() {
        let _ = checksum("select 1;");
    }
}
