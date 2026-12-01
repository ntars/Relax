//! relax-ffi：Flutter 侧唯一入口（手册 2.7.3）。
//!
//! 这个 crate 只做三件事：把 `relax-core` / `relax-client` 的函数包成 FFI、
//! 把 Rust 错误映射成 Dart 能分支的字符串、管理 tokio runtime 生命周期。
//! **业务逻辑一行不写**——所有实现都在被包的那个 crate 里。

mod api;
mod api_net;
mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. */

pub use api::*;
pub use api_net::*;
