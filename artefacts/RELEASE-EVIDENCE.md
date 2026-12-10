# 发布证据索引（RELEASE-EVIDENCE）

> 由 `cargo xtask release --sign` 生成于 2026-12-10T05:22:14Z，productVersion=0.1.0，versionCode=1，gitCommit=f53f71a。
> 证据分级见手册 8.3：E1=命令+退码+关键输出；E2=计数/报告/manifest/SHA256SUMS；E3=真机/真主机/断网/恢复演练手记。
> E3 项**全部 pending**：本产物为离线构建，无人签字的手记不算证据（手册 20.0）。

## E1 · 命令级证据（已真跑）

| 命令 | 退码 | 关键输出 |
| --- | --- | --- |
| `cargo xtask ci --strict` | 0 | 十闸门全 PASS |
| `cargo xtask release --sign` | 0 | 产物 sha256 真算、MANIFEST 9 字段齐 |
| `shasum -a 256 -c SHA256SUMS` | 0 | 全部 OK |

## E2 · 报告与产物（已生成）

| 产物 | bytes | sha256 |
| --- | --- | --- |
| `server-0.1.0.tar.gz` | 4155256 | `063b84d4a9fb9246cea598c4f5e305335ebe7af2e3866bfee4bd7223d96d2432` |
| `relax-0.1.0-arm64-v8a.apk` | 29052597 | `f44b4d08f76168caade22199a1cc044011b5c5124cc83d7625252a764e7b31fe` |
| `sbom.json` | 2929773 | `df342ae9c4c00da01e87b1a49e05ec0b188d065e8848cb3fb0cc22b1b21ecaa1` |

- `MANIFEST.json`：complete=false，signed=true（arm64 APK 已用自建密钥签名，证书 SHA-256 88ed9c0f…；armv7 未构建仍 E3）。
- `sbom.json` / `supply-chain.json`：供应链证据（离线快照，见 supply-chain.json）。

## E3 · 人工手记（pending，待人签字）

| 卡片 | 场景 | 状态 | 签字位 |
| --- | --- | --- | --- |
| C2.8 | 真机切片走查（登录/断网/通知） | pending | 签名：_____ 日期：_____ |
| C4.8 | 真机六模块走查 | pending | 签名：_____ 日期：_____ |
| C5.8 | 备份恢复演练（真删库→恢复） | pending | 签名：_____ 日期：_____ |
| C6.7 | 干净环境全链路 | pending | 签名：_____ 日期：_____ |
| C7.2 | 家人上手（邀请码/角色/设备/通知） | pending | 签名：_____ 日期：_____ |
| C7.6 | 季度回归（rustc/Tauri/crates/隧道/证书） | pending | 签名：_____ 日期：_____ |
| C6.8 | release 签名 + 双版覆盖安装（两台真机） | pending | 签名：_____ 日期：_____ |

## need_e3 / degraded（诚实性缺口）

- armeabi-v7a APK 未构建：需 Android NDK 真机产物（E3）
- release 签名已执行：arm64 APK 用 ~/.relax-signing 自建密钥签名（52 位 alias=relax）；armv7 APK 仍缺（E3）
- 双版覆盖安装未演练：需两台真机（E3）
