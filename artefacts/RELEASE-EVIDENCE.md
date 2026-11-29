# 发布证据索引（RELEASE-EVIDENCE）

> 由 `cargo xtask release --sign` 生成于 2026-11-29T06:46:46Z，productVersion=0.1.0，versionCode=1，gitCommit=073f75d。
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
| `server-0.1.0.tar.gz` | 1461240 | `7cf9e7c6f1650cd83e6382fa446b1c05cd864b9325ded80d6b267aa19bffc655` |
| `relax-0.1.0-arm64-v8a.apk` | 181179233 | `ad3164608d8c09641a43e10f92a01eac4034ead37680248d84fed51b67aae045` |
| `sbom.json` | 2852607 | `baafd5f796164b0eedd3ed7113482aaf6ea4ba2f56af8c4928fef38a6ce619c2` |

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
