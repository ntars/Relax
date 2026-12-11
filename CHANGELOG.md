# Relax Changelog

## [1.0.0] - 2026-12-11

首个可交付版本：本地优先的家庭同步套件（服务端 + Android 客户端 + 运维工具链）。
发布候选经 M0→M7 卡片硬化，产物与版本真值见 `artefacts/MANIFEST.json`、`artefacts/SHA256SUMS`。

### 发布标识（发布说明必备项）

- **productVersion**：`1.0.0`（单一源：`Cargo.toml [workspace.package].version`，`app/pubspec.yaml` / 本文件同步）
- **contractVersion**：`1.0.0`（`contracts/contract-version.json`；兼容范围 `1.0.0` ~ `1.255.255`）
- **schemaVersion**：`1`（备份清单 schema，`contracts/backup-manifest.schema.json` minimum=1）
- **versionCode**：`1`（`src-tauri/tauri.conf.json bundle.android.versionCode`，单调递增）
- **gitCommit**：见 `artefacts/MANIFEST.json` 的 `gitCommit` 字段（发布当次 HEAD）
- **rustcVersion / tauriVersion**：见 `artefacts/MANIFEST.json`（本次 `rustc 1.100.0` / Tauri `2.12.7`）

### Added
- M0 定基：13 份契约自洽，错误码 39 / 退出码 9 / 角色 5 / 能力 26
- 服务端：Axum 框架、邮箱邀请码登录、角色与设备、通知、六功能（chat/content/files/…）
- 客户端：Tauri 2 Android（arm64-v8a）、API 层与五态 BadgeState reducer
- 同步：outbox + applied_ops 幂等、游标、双端语义验收（`cargo xtask acceptance`）
- 运维：`relax doctor` / `gen-cert` / `migrate` / `backup` / `restore` / `serve`
- 安全矩阵 11 条真打、性能预算 6 项、供应链门禁（cargo-deny + --locked + SBOM）
- launchd 自启脚本（`deploy/launchd/`）、发布产物编排（`cargo xtask release --sign`）

### 当前发布状态（诚实性）

- **签名与真机属 E3**：keystore 位于仓库外 `~/keystores/relax.jks`，本次未执行 release 签名；
  `armeabi-v7a` APK 未构建，双版覆盖安装未真机演练。三项已记入 `MANIFEST.json` 的
  `degraded` / `need_e3`，`complete=false`、`signed=false`，绝不伪造签名或 APK。
- 已交付的真实产物：`server-1.0.0.tar.gz`（二进制 + migrations + deploy + README）、
  `relax-1.0.0-arm64-v8a.apk`、`sbom.json`，三者 sha256 见 `SHA256SUMS`（`shasum -a 256 -c` 反校验全 OK）。

### 回滚方式（发布说明必备项）

出事按「服务端 → 数据 → APK → 契约」顺序回滚，**不删旧包、不原地恢复、不降级契约**：

1. **服务端**：解压上一版 `server-<ver>.tar.gz` 覆盖，先 `relax migrate` 再启动；
   用 `launchctl kickstart -k gui/$(id -u)/dev.relax.server` 强制重启（不靠 KeepAlive 自发现）。
   schema 只前不后，上一版必须能读新 schema。
2. **数据**：用对应 manifest 恢复到临时目录，`relax restore --manifest <manifest> --target /tmp/relax-verify --verify-only`
   通过后再切流量；不在生产目录原地恢复。
3. **APK**：Android 不允许装更低 `versionCode`，回滚包必须用**更高** `versionCode` 重打同一份代码
   （存 `artefacts/rollback/`）。当前版本尚无上一版回滚包，属 E3 后续项。
4. **契约**：不降级契约版本，优先升级客户端；契约回退会造成旧端 `3003` 全停。

### Notes
- 初始脚手架阶段（M0）的项目结构与契约定义已在本版落地，后续材料按卡片逐步固化。
- 发布产物清单与校验值以 `artefacts/MANIFEST.json` / `artefacts/SHA256SUMS` 为准。
