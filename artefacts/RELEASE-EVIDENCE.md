# 发布证据索引（RELEASE-EVIDENCE）

> 由 `cargo xtask release --sign` 生成于 2026-12-11T05:02:49Z，productVersion=1.0.0，versionCode=2，gitCommit=4bfa864。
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
| `server-1.0.0.tar.gz` | 4115586 | `a8267bbb48dfe440a92a072c55d8013a17ffe7582c454e03e25f3ec49c0fe2d1` |
| `relax-1.0.0-arm64-v8a.apk` | 29052597 | `05ddd806fe96db86341282d27cdf50d6b2e2cf0880e89f4dcdf9c78483e873b9` |
| `relax-1.0.0-armeabi-v7a.apk` | 26660537 | `511b67252d3006ff2f270729cb1db28679511ef85e223c0c8131a097ec0c2072` |
| `sbom.json` | 2929773 | `df342ae9c4c00da01e87b1a49e05ec0b188d065e8848cb3fb0cc22b1b21ecaa1` |

- `MANIFEST.json`：complete=false，signed=true（自签 CN=Relax Family，非商店分发签名；其余缺口见下方 need_e3）。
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

- 双版覆盖安装未演练：需两台真机（E3）
