# 发布证据索引（RELEASE-EVIDENCE）

> 由 `cargo xtask release --sign` 生成于 2026-12-10T03:28:32Z，productVersion=0.1.0，versionCode=1，gitCommit=c810a8d。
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
| `server-0.1.0.tar.gz` | 4118898 | `5640425fb655bb795bd1fea6dd5b14aec65cb806830d9944e0f3a034d9959dd0` |
| `relax-0.1.0-arm64-v8a.apk` | 206285684 | `f1c5048bc00ead7d8c63efd187a723642b94eef53f4758dd2fe60dc1400035ff` |
| `sbom.json` | 2929773 | `df342ae9c4c00da01e87b1a49e05ec0b188d065e8848cb3fb0cc22b1b21ecaa1` |

- `MANIFEST.json`：complete=false，signed=false（诚实标注，见下方 need_e3）。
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
- release 签名未执行：keystore 在仓库外 ~/keystores/relax.jks（E3）
- 双版覆盖安装未演练：需两台真机（E3）
