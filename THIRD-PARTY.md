# 第三方组件与商标声明

Relax（悠然）
Copyright © 2026 星玖工作室 Ntarstudio

本文件是本仓库的第三方组件与商标声明。修改或再分发前请先读本文件与 [`LICENSE`](./LICENSE)。

---

## 一、范围与商标

本仓库全部代码、文档与契约统一适用根 `LICENSE`（MIT），不按目录区分，不存在第二套许可。

「Relax」「悠然」名称与图标不随代码授权。MIT 只给代码权利，不给商标权。

---

## 二、第三方组件

主要依赖（均以各自许可证分发）：

- tokio、axum、serde、thiserror、anyhow、tracing（MIT / Apache-2.0）
- rusqlite / tokio-rusqlite（MIT）
- Tauri 2（MIT / Apache-2.0）
- React、TypeScript（MIT / Apache-2.0）

依赖白名单只放 MIT / Apache-2.0 / BSD / ISC / Unicode-3.0，不引入 GPL / AGPL / SSPL。
白名单的机器可读版本在 `deny.toml`，由 `cargo deny` 与 `relax-xtask` 的供应链门禁执行。

---

## 三、再分发要求

再分发时须保留本文件、`LICENSE` 与第三方组件各自的许可证文本。

---

Copyright © 2026 星玖工作室 Ntarstudio.
