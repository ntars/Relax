//! 渐进式门禁框架。每个闸门返回 Pass / Skip / Fail，统一在 ci 编排中汇总。

mod acceptance;
mod ci;
mod docs;
mod flutter;
mod gen;
mod no_skips;
mod perf;
mod quality;
mod release;
mod scan;
mod security;
mod size;
mod supply_chain;
mod ui;
mod validate;
mod version;

pub use acceptance::run_acceptance;
pub use ci::run_ci;
pub use docs::check_docs;
pub use flutter::check_flutter;
pub use gen::{check_gen, gen_ts};
pub use no_skips::check_no_skips;
pub use perf::run_perf;
pub use quality::{check_clippy, check_fmt, check_test};
pub use release::run_release;
pub use security::run_security;
pub use size::check_size;
pub use supply_chain::run_supply_chain;
pub use ui::check_ui;
pub use validate::validate_all;
pub use version::{apk_upgrade_check, check_version};

use std::path::PathBuf;

/// workspace 根目录（由本 crate 的编译期清单路径上溯三级得到，与运行 cwd 无关）。
pub(crate) fn root() -> PathBuf {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    manifest
        .parent()
        .and_then(|p| p.parent())
        .map(|p| p.to_path_buf())
        .unwrap_or(manifest)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Outcome {
    Pass,
    /// 渐进式 ci 的保留语义：未来新增闸门未建成时记 SKIP，--strict 会判红。
    #[allow(dead_code)]
    Skip,
    Fail,
}

#[derive(Debug)]
pub struct GateResult {
    pub outcome: Outcome,
    pub detail: String,
}

impl GateResult {
    pub fn pass(detail: impl Into<String>) -> Self {
        Self {
            outcome: Outcome::Pass,
            detail: detail.into(),
        }
    }
    #[allow(dead_code)]
    pub fn skip(detail: impl Into<String>) -> Self {
        Self {
            outcome: Outcome::Skip,
            detail: detail.into(),
        }
    }
    pub fn fail(detail: impl Into<String>) -> Self {
        Self {
            outcome: Outcome::Fail,
            detail: detail.into(),
        }
    }
    pub fn tag(&self) -> &'static str {
        match self.outcome {
            Outcome::Pass => "PASS",
            Outcome::Skip => "SKIP",
            Outcome::Fail => "FAIL",
        }
    }
}
