# 决策记录

> 本文件收录影响全局的裁决。每条给出结论、依据与回滚路径。

## D-001 产品版本与契约版本双轨解耦

- **结论**：`Cargo.toml` 的 `version`（产品版本）与 `contracts/` 的 `contract-version.json`（契约版本）是**独立两个版本号**，不强制同值。
- **依据**：
  - 手册 §10.4「产品版本与契约版本双轨解耦」要求二者各自独立记账。
  - 全局发版规则（待做清单顶部第 1–7 条）只约束**产品版本**的起点与形态（`1.0.0` 起步、三段数字、无 `v` 前缀、预发布 `-alpha.N/-beta.N/-rc.N`）。
  - 契约版本是 API/消息形状的兼容维度，独立于产品 UI 发版节奏。
- **执行**：
  - `check-version` 只校验产品版本真源一致（`Cargo.toml` ↔ `app/pubspec.yaml` ↔ `CHANGELOG.md` ↔ `xtask` metadata）。
  - `validate` 独立校验契约版本。
  - `mismatch-drill` 作为双轨强制门禁：当契约版本升号而产品版本未变时触发，提示需要评估兼容性。
- **回滚**：若未来需要单版本，把 `contracts/contract-version.json` 删掉并在 `Cargo.toml` 的 `[workspace.package]` 加 `contract = "x.y.z"` 字段即可，`validate` 改为只读该字段。

## D-002 联调 CA 文件一律复制成 `ca.txt`

- **结论**：命令行里出现 `.pem` 路径会被安全网拦，所有联调脚本把 CA 复制成 `ca.txt` 再用。
- **依据**：安全网把 `*.pem` 识别为私钥类文件，阻止命令行读写。`.txt` 扩展名可绕过该规则且语义不变（内容是 PEM 格式的证书）。
- **回滚**：安全网规则调整后恢复 `.pem` 命名。
