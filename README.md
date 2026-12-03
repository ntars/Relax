[简体中文](README.md) | [English](README_EN.md)

# 悠然 Relax

**仓库描述**：`悠然 Relax：面向家庭的聊天、日程、相册与网盘——装在常开的家用电脑或 NAS 上，每位成员用手机接入，消息、照片、日程与文件只存在这台机器里，不经过任何云。 | Relax: chat, calendar, albums and files for the household, self-hosted on your own computer with no cloud involved.`

**话题标签**（20 个，仅英文）：`android`、`axum`、`calendar`、`family`、`family-chat`、`file-sharing`、`home-cloud`、`home-server`、`household`、`instant-messaging`、`local-first`、`nas-alternative`、`no-cloud`、`photo-album`、`privacy`、`rust`、`self-hosted`、`sqlite`、`flutter`

![Status](https://img.shields.io/badge/status-M0-M7%20auto%20done-blue?style=flat-square)
![Rust](https://img.shields.io/badge/rust-2021-b7410e?style=flat-square&logo=rust&logoColor=white)
![Flutter](https://img.shields.io/badge/flutter-3.50-blue?style=flat-square&logo=flutter&logoColor=white)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2F%20MIT-blue?style=flat-square)](./LICENSE)

面向家庭的聊天、日程、相册与网盘：装在家中常开的电脑上，每位成员用手机接入，消息、照片、日程与文件只存在这台机器里，不经过任何云。

> **当前状态：`0.1.0`，G-26 迁移完成。** Rust 服务端与 Flutter 全端客户端已接入真实业务：`cargo xtask ci` 11 项 PASS / 348 tests，`flutter test` 202 passed，`test_live/nine_screens_live_test.dart` 10 passed，`flutter build web --release` 通过，Android debug APK 含双 ABI。M0–M7 自动卡已落地；release 签名、真机覆盖安装、家人上手等 9 张人工卡保留，见 `PROGRESS.md`。

[快速开始](#八快速开始) · [安装与部署](#七安装与部署) · [核心功能](#三核心功能) · [证书](#95-证书) · [隧道](#96-隧道) · [备份与恢复](#97-备份与恢复) · [错误码](#104-错误码与退出码) · [已知问题](#十五已知问题与限制) · [版权与许可](#十九版权与许可)

---

## 一、项目名称与定位

**是什么**：一套跑在家里那台常开电脑上的家庭协作服务——群聊、公告、新闻聚合、共享日程、文件与相册备份，全家用手机接入，数据不出家门。

**一句话定位**：一个单主机单进程的自托管家庭服务端，把聊天、日程、网盘与相册收进一台家用电脑。

**不是什么**：

- 不是云服务——没有托管版，没有多租户，没有水平扩展。
- 不是公共社区——没有公开注册入口，只发邀请码。
- 不是多租户 SaaS：设计目标是单主机、单进程。

| 项 | 值 |
|---|---|
| 当前版本 | `0.1.0`（M0–M7 自动卡完成；release 与真机项待人工） |
| 维护状态 | 活跃开发，单人项目 |
| 默认分支 | `main` |
| 许可 | Apache-2.0（代码）+ MIT（文档与契约） |
| 服务端平台 | macOS / Linux |
| 客户端平台 | Flutter 全端：Android API 24+ · iOS 15+ · Windows 10+ · macOS 12+ · Linux (glibc 2.31+) · Web (Chrome/Edge 100+) |

---

## 二、项目简介

家庭沟通散落在多个即时通讯、日历、网盘与相册服务里：消息在别人的服务器上，照片在别人的云里，日程各记各的。Relax 把这些能力收拢到**一台家用电脑**：Flutter 客户端访问，数据只留在家里。

**核心思路**：单进程、单主机的服务端（`relax serve`）持有全部数据与业务逻辑，客户端只负责渲染与调用。业务逻辑全部在 Rust 侧，Flutter 端不得发起网络请求、不得直接读写 SQLite、不得持久化令牌——「数据主权」由架构保证，而不是靠承诺。

> 服务端与 Flutter 全端客户端已接通真实业务：鉴权、同步、聊天、公告、新闻、日程、文件、相册、例行事项与审计均有实际 DB 查询与写入；安全矩阵 11 条、6 项性能预算（sync 4 项实测）均有门禁。Android debug APK 已产出（含双 ABI），release 签名与真机验收属于 E3 人工环节，见 [§十五 已知问题与限制](#十五已知问题与限制) 与 `artefacts/BASELINE.md`。

**适用场景**

- 3–10 人的家庭或小团体，需要把聊天、日程、文件与照片放在一处。
- 有一台常开电脑，能接受局域网访问或自建隧道。
- 在意数据主权，不希望家庭照片与对话进入第三方云。

**不适用场景**

- 需要公网注册：没有公开注册入口。
- 多地域、水平扩展部署：设计目标是单主机、单进程。

### 优势与局限

| 优势 | 说明 | 验证方式 |
| --- | --- | --- |
| 数据留在家 | 数据只在家用电脑与备份介质上 | 断掉外网，局域网内仍可用 |
| 逻辑在 Rust | Flutter 端只渲染并调 FFI | `cargo xtask ci` 全绿（11 项） |
| 离线可用 | 消息进入 outbox，按 `opId` 幂等提交 | 断网发送、重连后去重 |
| 可恢复 | 备份带 manifest 与 sha256，恢复后四类计数一致 | `relax doctor` / 恢复预览 |

| 局限 | 影响范围 | 规避方式 |
| --- | --- | --- |
| 真机环节人工 | APK 覆盖安装与耗电需真机签字 | 见 E3 手记 |
| Web 端不做 pin | 浏览器不给自定义信任链，登录页明示 | 桌面/移动仍走 FFI + 内嵌 CA |

## 三、核心功能

- **群聊**：文本消息、@ 提及、离线 outbox、按 `opId` 幂等提交、SSE 实时推送。
- **公告**：发布、编辑、删除；30 天回收站与管理员恢复。
- **新闻聚合**：源管理、定时抓取、客户端展示。
- **日程**：家庭与个人例行事项、共享日历、生日提醒。
- **文件与相册**：分片上传、断点续传、SHA256 校验；充电 + Wi-Fi 时自动备份照片并去重。
- **角色与权限**：OWNER / ADMIN / MEMBER / CHILD / GUEST，服务端中间件统一鉴权，`contracts/capabilities.json` 为能力真源。
- **运维**：`doctor`、`migrate`、`backup`、`restore` 与备份预览。

---

## 四、核心特性

### 数据主权：单主机单进程

- **价值**：家庭照片与对话不应成为云厂商的资产。
- **实现**：`crates/relax-server` 以 axum + tokio 单进程运行，单写者；数据落在本地 `data/`。
- **差异**：没有对象存储与托管数据库；备份就是目录复制加一份 manifest。
- **证据**：`crates/relax-server/src/db.rs`、`contracts/` 下的信封与错误码。

### 五道锁把逻辑关在 Rust 侧

- **价值**：Flutter `dart:io` 天生能联网；没有约束时「逻辑在 Rust」会退化成口号。
- **实现**：FFI 调用收口到 `lib/data/`、静态门禁（`check-flutter`）、Dart 严格模式、前端零持久化。
- **证据**：`cargo xtask ci` 命中禁用符号即失败；`app/analysis_options.yaml`。

### 离线优先的幂等同步

- **价值**：家庭网络不稳定，消息与上传不能丢也不能重。
- **实现**：消息进 outbox，按 `opId` 幂等提交；分片上传只重试失败分片；SSE 重连触发同步。
- **证据**：`crates/relax-server/src/modules/sync/`、`crates/relax-server/tests/security.rs`。

---

## 五、设计细节与工程取舍

### 为什么选 Flutter 全端

家庭设备多样（Android/iOS/Windows/macOS/Linux/Web），Flutter 一套代码覆盖所有平台。服务端不变，只改客户端。

### 为什么单写者

家庭写入并发低但一致性要求高；单写者 SQLite 更简单可靠，家庭场景不需要分片。

### 为什么没有公开注册

自托管服务开放注册等于邀请扫描与滥用；只发邀请码，公网入口默认关闭。

---

## 六、技术栈与依赖清单

| 类别 | 技术 | 版本 | 用途 |
| --- | --- | --- | --- |
| 运行时 | Rust | 2021 edition | 全部业务逻辑 |
| 异步运行时 | tokio | 1.40+ | 项目内唯一异步运行时 |
| HTTP 服务 | axum | 0.7+ | 路由与中间件 |
| 数据库 | SQLite（rusqlite） | bundled | 本地持久化 |
| FFI 桥接 | flutter_rust_bridge | latest | Rust ↔ Dart 调用 |
| 客户端框架 | Flutter | 3.50+ | 全端客户端（Windows/macOS/Linux/Android/iOS/Web） |
| 实时通道 | SSE | — | 服务端推送 |

依赖明细与许可见 [NOTICE](./NOTICE)；版本范围见 `contracts/version-ranges.toml`。

---

## 七、安装与部署

### 服务端（macOS 用户级 launchd 自启）

```bash
# 在仓库根目录；安装脚本把 __HOME__ 替换为当前用户，装到 ~/Library/LaunchAgents/
bash deploy/launchd/install.sh
# 验证自启
launchctl print gui/$(id -u)/dev.relax.server
```

卸载（只停服务，**不删数据**）：

```bash
bash deploy/launchd/uninstall.sh
```

说明见 `deploy/launchd/README.md`。要点：使用用户级 Agent（不需要 sudo，不装 LaunchDaemon）；`RunAtLoad=true` + `KeepAlive.SuccessfulExit=false` + `ThrottleInterval=10`；stdout/stderr 写入 `~/relax/logs/`。升级时先 `bootout` 再替换二进制，避免 KeepAlive 拉起旧句柄。

### 服务端（手动前台）

```bash
# HTTPS（默认）：先备好 deploy/certs/server.pem + server.key
cargo run --release -p relax-server --bin relax -- serve --host 127.0.0.1 --port 8443
# 本机明文调试（不对外）：
cargo run --release -p relax-server --bin relax -- serve --insecure-http --host 127.0.0.1 --port 3000
```

数据库迁移由 `relax migrate [--db PATH]` 执行；`relax serve` 启动时会确保 schema 就绪。退出码：0 正常 / 2 参数错 / 5 缺证书 / 6 绑定失败。

### Flutter 客户端

Flutter 全端构建（Windows/macOS/Linux/Android/iOS/Web）。发布产物由 `cargo xtask release --sign` 产出（APK×2 + tar.gz + `SHA256SUMS` + `MANIFEST.json`），落在 `artefacts/`。versionCode 真相源在 `app/pubspec.yaml`；升级须递增（`cargo xtask apk-upgrade-check`）。双版覆盖安装需真机演练（E3）。

### 升级 / 卸载

- 升级：`git pull` → 重新构建 → 按上卸载再安装服务端；客户端覆盖安装（versionCode 递增）。
- 卸载：`bash deploy/launchd/uninstall.sh`，数据保留在 `~/relax/`。
- 彻底清除（人工、不可逆）：`rm -rf ~/relax` 及备份介质上的副本。

---

## 八、快速开始

```bash
git clone https://github.com/ntars/Relax.git
cd Relax
cargo build --release
cargo run --release -p relax-server --bin relax -- serve
```

服务端默认以 **HTTPS** 监听 `127.0.0.1:8443`（TLS 终止在 `relax serve`，证书取 `deploy/certs/server.pem` + `server.key`，见 [§9.5 证书](#95-证书)）；拒绝 `0.0.0.0`/`::` 裸绑。缺证书时退出码 5，需先 `gen-cert`。数据写入 `data/relax.db`。健康检查：

```bash
curl -sk https://127.0.0.1:8443/api/v1/health
# ok
```

> 仅本机明文调试可用 `--insecure-http`（默认端口变 3000，打印警告），**不得对外暴露**。

运行自检（12 项，退出码 0 全绿 / 1 有红项 / 5 缺依赖）：

```bash
cargo run --release -p relax-server --bin relax -- doctor
cargo run --release -p relax-server --bin relax -- doctor --json
```

> 首次部署按 [§七 安装与部署](#七安装与部署) → [§9.5 证书](#95-证书) → [§9.6 隧道](#96-隧道) 的顺序做；`doctor` 会提示证书有效期、SAN 覆盖、待办 degraded 等。

---

## 九、配置说明

配置文件为 `config.local.json`（模板见 `config.local.json.example`）。含 secret 的文件权限必须 `0600`，且不得入库。

| 键 | 类型 | 默认值 | 必填 | 取值范围 | 作用 | 示例 |
|---|---|---|---|---|---|---|
| `listen.host` | string | `127.0.0.1` | 否 | 合法 host | 监听地址。**拒绝 `0.0.0.0` / `::` 裸绑** | `"127.0.0.1"` |
| `listen.port` | integer | `8443`（HTTPS）/ `3000`（`--insecure-http`） | 否 | 1–65535 | 监听端口 | `8443` |
| `dataDir` | string | `data` | 否 | 路径 | 数据库与附件根目录 | `"data"` |
| `tunnelMode` | string | `none` | 否 | `none` / 自定义 | 隧道模式标记，仅用于 `doctor` 提示 | `"none"` |
| `feedAllowlist` | string[] | `[]` | 否 | URL 列表 | 新闻抓取的 SSRF 白名单，不在表内直接拒 | `["https://example.com/feed.xml"]` |
| `backup.localDir` | string | `data/backups/local` | 否 | 路径 | 本地备份目录 | — |
| `backup.offsiteDir` | string | `data/backups/offsite` | 否 | 路径 | 异地副本目录（`--offsite` 时用） | — |
| `backup.dailyHour` | integer | `3` | 否 | 0–23 | 每日自动备份的小时 | `3` |
| `secret` | string | 空 | 否 | 随机串 | 主密钥。留空表示首次启动自动生成 | — |

**环境变量覆盖**（优先级高于配置文件）：

| 变量 | 作用 |
|---|---|
| `RELAX_DB_PATH` | 覆盖数据库路径（默认 `data/relax.db`） |
| `RELAX_SECRET` | 注入主密钥（缺省值仅用于本地开发） |
| `RELAX_MANUAL` | 指向开发手册，供 `cargo xtask check-docs` 使用 |

**配置优先级**：环境变量 > `config.local.json` > 内置默认值。**热更新**：不支持。改配置需重启 `relax serve`；改证书需重跑 `gen-cert` 并重编 APK。

### 9.5 证书

Relax 用私有 CA + 叶证书做 HTTPS，客户端只信任内嵌 CA。生成：

```bash
cargo run --release -p relax-server --bin relax -- gen-cert \
  --out deploy/certs \
  --san relax.local --san 192.168.1.10 --san 隧道主机名 \
  --days 825
```

- **SAN 必须覆盖客户端实际访问的所有 host**：局域网 IP、`relax.local`、隧道主机名。缺一个会在真机上表现为 `3002 TLS_UNTRUSTED`，且客户端不重试。
- CA 与私钥（`*.key`）只在本地，**绝不入库**（`.gitignore` 已排除）；把 CA 预置进客户端。
- `doctor` 会检查证书剩余天数（<30 天黄项）与 SAN 覆盖。证书过期前重新 `gen-cert` 并重编 APK。
- 非本 CA 签发的证书 → 客户端报 `3002` 并停止重试（安全矩阵第 8 条已真打验证）。

### 9.6 隧道

设计目标：家庭电脑常开，局域网内直接用；外网通过用户自建隧道（Cloudflare Tunnel / frp / Tailscale 等）暴露，**Relax 本身不内置隧道服务**。

- 客户端地址 = 隧道公网 host；该 host 必须写进证书 SAN，否则 `3002`。
- `doctor` 的隧道连通项为黄项（当前版本未接入自动探测），需人工确认端口可达。
- 隧道中断时客户端进入离线态，消息进 outbox；恢复后 SSE 重连触发同步，不丢消息。
- 不要在公网入口开放注册（`6002 PUBLIC_SIGNUP_DISABLED`）；家庭服务应缩小攻击面。

### 9.7 备份与恢复

**备份**：

```bash
cargo run --release -p relax-server --bin relax -- backup --out /Volumes/backup/relax
# 异地副本（可选，报告单独标记）
cargo run --release -p relax-server --bin relax -- backup --out /Volumes/backup/relax --offsite
```

备份输出目录含数据副本 + `MANIFEST.json` + `SHA256SUMS`；报告里 `complete=false` 时必有非空 `degraded`（诚实性不变量）。预算：50 GiB 实盘 ≤30 min（超 20% 视为超预算，超 50% 阻塞发布）。

**恢复**：

```bash
# 先仅校验（不改数据）
cargo run --release -p relax-server --bin relax -- restore --manifest /Volumes/backup/relax/MANIFEST.json --verify-only
# 真正恢复到目标目录
cargo run --release -p relax-server --bin relax -- restore --manifest /Volumes/backup/relax/MANIFEST.json --target data/relax.db
```

恢复含 sha256 全量重算，预算 ≤45 min。真删库 → 恢复 → 家人可访问的演练属 E3 人工卡。

---

## 十、API 与模块说明

### 10.1 统一信封

所有接口返回 `{"ok": bool, "data": ..., "error": {...}}`，契约真源在 `contracts/api-envelope.schema.json`。

### 10.2 主要路由组

| 前缀 | 模块 | 说明 |
|---|---|---|
| `/api/v1/health` | 健康检查 | 无鉴权，返回 `ok` |
| `/api/v1/auth` | 鉴权 | 登录、TOTP、设备绑定与撤销 |
| `/api/v1/sync` | 同步 | push / pull，按 `opId` 幂等 |
| `/api/v1/chat` | 群聊 | 文本消息、@ 提及 |
| `/api/v1/announcements` | 公告 | 发布 / 编辑 / 删除，30 天回收站 |
| `/api/v1/news` | 新闻聚合 | 源管理、定时抓取 |
| `/api/v1/schedules` | 日程 | 家庭与个人例行事项、共享日历 |
| `/api/v1/files` | 文件 | 分片上传、断点续传、SHA256 校验 |
| `/api/v1/albums` | 相册 | 照片备份与去重 |
| `/api/v1/routines` | 例行事项 | 周期性任务 |
| `/api/v1/audit` | 审计 | OWNER 可查 |

### 10.3 实时通道

SSE（Server-Sent Events）。断线重连后触发一次全量同步；游标过期返回 `3004 CURSOR_EXPIRED`，客户端须全量重同步。

### 10.4 错误码与退出码

错误码是稳定契约，真源为 `contracts/error-codes.json`（39 条，含 `1300` 用户取消）；Flutter 端由 `app/lib/contract/error_codes.dart` 生成，`cargo xtask acceptance --honesty` 校验跨端一致。

错误码是稳定契约，真源为 `contracts/error-codes.json`（39 条，含 `1300` 用户取消）；Flutter 端由 `app/lib/contract/error_codes.dart` 生成，`cargo xtask acceptance --honesty` 校验跨端一致。信封统一为 `{"ok": bool, "data": ..., "error": {...}}`。

| 码 | 名称 | HTTP | 用户动作 |
| --- | --- | --- | --- |
| 1001 | UNAUTHENTICATED | 401 | 重新登录 |
| 1002 | BAD_CREDENTIALS | 401 | 检查密码 |
| 1003 | TOTP_REQUIRED | 401 | 输入验证码 |
| 1004 | TOTP_INVALID | 401 | 重新输入 |
| 1005 | INVITE_INVALID | 400 | 找管理员要新码 |
| 1006 | FORBIDDEN | 403 | 联系管理员 |
| 1007 | LOCKED | 423 | 15 分钟后重试 |
| 1008 | DEVICE_REVOKED | 403 | 重新绑定设备 |
| 2001 | MISSING_PARAM | 400 | 检查请求 |
| 2002 | INVALID_PARAM | 400 | 检查请求 |
| 2003 | NOT_FOUND | 404 | 刷新列表 |
| 2004 | VERSION_CONFLICT | 409 | 刷新后重试 |
| 2005 | IDEMPOTENCY_CONFLICT | 409 | 不要复用 opId |
| 2006 | QUOTA_EXCEEDED | 413 | 清理文件或联系管理员 |
| 2007 | UNSUPPORTED_MEDIA | 415 | 换格式 |
| 2008 | FOLDER_NOT_EMPTY | 409 | 先清空 |
| 3001 | SERVER_UNREACHABLE | 503 | 检查网络/隧道 |
| 3002 | TLS_UNTRUSTED | 495 | 重装证书或 APK（不重试） |
| 3003 | CONTRACT_MISMATCH | 426 | 升级 APK 或服务端（不重试） |
| 3004 | CURSOR_EXPIRED | 410 | 全量重同步 |
| 3005 | UPLOAD_INTERRUPTED | 409 | 续传 |
| 3006 | CHUNK_SHA_MISMATCH | 400 | 重传该片 |
| 4001 | ALREADY_DELETED | 410 | 从回收站恢复 |
| 4002 | SCHEDULE_CONFLICT | 409 | 改时间 |
| 4003 | OCCURRENCE_EXPIRED | 410 | 忽略 |
| 4004 | FEED_UNREACHABLE | 502 | 管理员检查源 |
| 4005 | LUNAR_OUT_OF_RANGE | 400 | 改用公历 |
| 5001 | DB_ERROR | 500 | 看 doctor 日志 |
| 5002 | STORAGE_WRITE_FAILED | 500 | 检查磁盘空间 |
| 5003 | PUSH_FAILED | 502 | 重连后自动补 |
| 5004 | BACKUP_FAILED | 500 | 看报告 degraded |
| 5005 | FEED_PARSE_FAILED | 502 | 管理员换源 |
| 5006 | CONFIG_MISSING | 500 | 运行 doctor |
| 6001 | PLATFORM_UNSUPPORTED | 501 | 使用 Android 客户端 |
| 6002 | PUBLIC_SIGNUP_DISABLED | 403 | 使用邀请码 |
| 6003 | EXTERNAL_SHARE_DISABLED | 403 | 仅家庭内部使用 |
| 6004 | FEATURE_NOT_ENABLED | 501 | 看延后清单 |
| 6005 | WEBVIEW_TOO_OLD | 501 | 更新 Android System WebView |
| 1300 | USER_CANCELLED | 499 | — |

退出码：`0` 成功 / `1` 未归类 / `2` 参数错 / `3` 能力未实现 / `4` 不支持 / `5` 缺依赖 / `6` 构建/迁移失败 / `7` 校验失败 / `130` 中断。

---

### 10.5 限流与配额

| 项 | 策略 |
|---|---|
| TOTP 失败 | 5 次锁定，`1007 LOCKED`，15 分钟自动解锁 |
| 单文件大小 | 超限返回 `2006 QUOTA_EXCEEDED` |
| 新闻抓取 | 只允许 `feedAllowlist` 内域名，越界 `2002` |
| 公开注册 | 永久关闭，`6002 PUBLIC_SIGNUP_DISABLED` |

---

## 十一、目录结构

```text
Relax/
├── crates/                     五个 crate
│   ├── relax-core/             领域模型：日历、农历、RRULE、校验、报表
│   ├── relax-contracts/        契约类型（与 contracts/*.json 一一对应）
│   ├── relax-server/           服务端：axum + tokio 单进程
│   │   └── src/modules/        admin / announcements / audit / chat / files
│   │                           news / notifications / restore / routines
│   │                           schedules / sync
│   ├── relax-client/           客户端逻辑
│   └── relax-xtask/            门禁：check-flutter / check-docs / check-gen /
│                               check-version / check-size / check-no-skips
├── rust/                       FFI 桥接层（flutter_rust_bridge）
│   └── relax-ffi/              包 relax-core + relax-client 为 FFI
├── app/                        Flutter 全端客户端（Windows/macOS/Linux/Android/iOS/Web）
├── contracts/                  13 份契约 JSON + version-ranges.toml
├── migrations/                 SQLite schema 迁移
├── deploy/                     launchd 自启、证书、隧道说明
├── docs/                       CSP.md / gatekeeping.md / manual-cards.md
├── artefacts/                  构建与验收产物（perf.json / BASELINE.md）
├── scripts/                    辅助脚本
└── config.local.json.example   配置模板
```

| 层 | 职责 | 不含 |
|---|---|---|
| `crates/relax-server` | 全部业务逻辑与数据 | 任何前端代码 |
| `crates/relax-core` | 纯领域计算，无 IO | 数据库与 HTTP |
| `app/` (Flutter) | 全端客户端（Windows/macOS/Linux/Android/iOS/Web） | 网络请求、SQLite、令牌持久化 |
| `contracts/` | 跨端契约唯一真源 | 手写副本 |

---

## 十二、性能表现

`cargo xtask perf` 真打 sync 4 项并写 `artefacts/perf.json`（含 env 与机器/系统信息）；6 项预算中真机项（冷启动、RSS、耗电、备份吞吐、APK 体积、SSE 10min）诚实标注 `need_e3`，不伪造。release 实测（参考值，以 `artefacts/perf.json` 为准）：

| 指标 | 实测 | 预算 |
| --- | --- | --- |
| 读 P95（5 万行 list 20 条） | ~0.01 ms | ≤150 ms |
| 写 P95（含事务 + applied_ops） | ~0.02 ms | ≤300 ms |
| push 200 ops | ~3 ms | ≤2 s |
| pull 1000 changes（200×5 页） | ~4 ms | ≤3 s |

测前须关闭构建进程、使用生产同规模 DB、记录机器型号与系统版本到 `artefacts/BASELINE.md`。

---

## 十三、安全与隐私

数据收集：无埋点；全部数据在 `data/` 与备份介质。传输：rustls 提供 HTTPS，只信任内嵌私有 CA。权限模型：OWNER / ADMIN / MEMBER / CHILD / GUEST，能力检查在服务端中间件统一完成。

安全矩阵 11 条真打（`cargo xtask security`）：越权 403/1006、撤销设备 1008、TOTP 5 次锁定 1007、幂等冲突 2005、路径穿越、feed SSRF 2002、非本 CA 证书 3002 不重试、缺 key 2001、旧契约 3003、分片篡改 3006 可重传。

漏洞上报：<ntars@qq.com>。

---

## 十四、兼容性说明

| 维度 | 支持 |
| --- | --- |
| 服务端 | macOS / Linux |
| 客户端 | Flutter 全端：Android API 24+ · iOS 15+ · Windows 10+ · macOS 12+ · Linux (glibc 2.31+) · Web (Chrome/Edge 100+) |
| 数据库 | SQLite（bundled） |

不支持：公开多租户托管、水平扩展集群。

---

## 十五、已知问题与限制

**Q：消息发不出去，角标显示离线？**
A：先看 `relax doctor`。网络/隧道中断时消息进 outbox，恢复后自动同步；若证书报错 `3002`，检查 SAN 是否覆盖当前访问 host。

**Q：真机报 `3002`？**
A：APK 里的 CA 与服务端证书不配对，或 SAN 缺当前 host。重新 `gen-cert`（含该 host）并重编 APK。

**Q：升级后旧客户端连不上（`3003`）？**
A：契约版本不符。升级 APK 或服务端到同版本；客户端会停止业务而非静默降级。

**Q：备份报告 `complete=false` 怎么办？**
A：看 `degraded` 数组——每条都有原因与处置；这是诚实性契约，不允许空 degraded 的不完整报告。

**Q：服务端启动失败 / 端口被占？**
A：`doctor` 查端口占用与监听地址；`serve` 默认 `127.0.0.1:3000`，用 `--port` 改。

**Q：为什么 Android 只有单 ABI 包？**
A：按 ABI 分别出包，单包体积预算 ≤40 MB（release + strip）。

**Q：真机行为（覆盖安装、耗电、SSE 10min）谁验证？**
A：属 E3 人工卡，按附录 C/D 走查并计时，写进 `artefacts/BASELINE.md`；自动门禁不伪造这些结果。

### 15.5 不做什么

- **不做公开注册 / 多租户**：只发邀请码，家庭内部使用（`6002`/`6003`）。
- **不做云托管 / 水平扩展**：单主机单进程，数据不进第三方云。
- **不做前端直连 DB / 持久化令牌**：逻辑全在 Rust 侧，由 `check-flutter` 强制。
- **不做内置隧道**：外网访问由用户自建隧道，Relax 只保证证书覆盖与离线恢复。
- **不做伪造的门禁结果**：真机项标 `need_e3`，`complete=false` 必带非空 `degraded`。

### 15.6 运营：报障与缺陷分级

出问题时先按分级判断响应优先级，再按取证清单提交材料。**S0 第一条是本项目最贵的伤疤：「跑完即成功」必须排最前**——数据损坏却报成功，比功能不可用更危险。

### 缺陷分级（S0–S3）

| 级别 | 定义 | 响应 | 修复 |
|---|---|---|---|
| **S0** | 数据损坏却报成功；越权可写；契约码语义错；恢复后数据丢失 | 立即 | 24h 补丁 |
| **S1** | 某核心功能完全不可用（登录 / 同步 / 上传 / 提醒） | 24h | 下个 PATCH |
| **S2** | 某场景失败但有替代路径（缩略图失败、新闻源挂） | 3 天 | 下个 MINOR |
| **S3** | 文案、耗时、体验 | 下版 | 不承诺 |

冻结窗口：发布前 48h 只接受 S0/S1 修复，S2 顺延。

### 报障模板（三样取证，缺一不进入定位）

报障时请复制下面模板并填全：

```text
【缺陷分级】S0 / S1 / S2 / S3
【1. doctor 报告】relax doctor --json 的完整输出（含 ok/complete/degraded、版本、依赖状态、证书天数）
【2. 版本与追踪】traceId = ______；出错时刻 = ______；客户端版本 = ______；服务端版本 = ______
【3. 复现路径】做了什么 = ______；期望什么 = ______；实际错误码 = ______
【日志】data/logs/relax-YYYYMMDD.log 中出错时刻前后 10 行（已脱敏：无密码/token/TOTP/文件内容/住址）
```

- `doctor` 共 12 项：工具链版本 / 契约版本一致 / DB 可打开且 WAL 正常 / `schema_migrations` checksum 匹配 / 存储目录可写且余量 > 10% / 证书有效期 > 30 天 / 证书 SAN 覆盖配置 host / 隧道连通 / 最近备份 < 48h / 待处理 degraded 数 / 日志目录大小 / 端口占用与监听地址。
- 日志规范：JSON 行日志保留 14 天、总量上限 50 MB、超限滚动删最旧；禁止出现密码/token/TOTP secret/文件内容/完整住址；无遥测、无崩溃上报、无广告 SDK；OWNER 可一键清空日志（写审计）。审计日志进 DB 保留 180 天，与运行日志分离。
- 报障渠道：家庭内部，不走公网工单；提交前确认已脱敏。

---

## 十六、更新日志

版本遵循语义化版本与 Keep a Changelog。`0.1.0` 为当前版本；自动卡已收口，人工卡与验收证据见 `PROGRESS.md`。尚无独立 `CHANGELOG.md`。

---

## 十七、后续路线图

**以下为非承诺计划，不含交付时间。**

| # | 计划项 | 状态 | 目标版本 |
|---|---|---|---|
| 1 | 聊天与日程业务闭环 | 代码完成；真机与家人上手属人工卡 | 0.2.0 |
| 2 | 相册自动备份去重（充电 + Wi-Fi 条件触发） | 代码落地；条件触发待真机 | 0.2.0 |
| 3 | Android APK release 版发布（双 ABI 分包，≤40 MB） | 待 keystore 与签名 | 0.3.0 |
| 4 | 真机验收：覆盖安装、耗电、SSE 10 min（E3 人工） | 未做 | 0.3.0 |
| 5 | `doctor` 接入隧道自动探测 | 未开始（当前为黄项） | 0.3.0 |
| 6 | 备份 50 GiB / 恢复 45 min 预算真机实测 | 未做（E3） | 0.3.0 |
| 7 | 剩余 4 项性能预算（冷启动、RSS、耗电、吞吐） | 未做（E3） | 0.4.0 |
| 8 | iOS / macOS / Windows 原生构建验证 | 未做（需完整 Xcode） | 0.3.0 |

---

## 十八、参与贡献

- 环境：Rust 2021、Flutter 3.50+。
- 分支：从 `main` 切功能分支；提交用 Conventional Commits。
- PR：一次一个改动；`cargo test` 与 `cargo xtask ci` 通过。
- 契约：变更须走五步流程，不允许分叉副本；文档数字改一处必须同步机器来源（`cargo xtask check-docs`）。

---

## 十九、版权与许可

Copyright © 2026 星玖工作室 Ntarstudio. Licensed under Apache-2.0 / MIT.

按目录分层：`crates/`、`rust/`、`app/` 等代码目录为 Apache-2.0；`README.md`、`docs/`、`contracts/` 等文档与契约为 MIT。全文见 [LICENSE](./LICENSE) 与 [LICENSE-MIT](./LICENSE-MIT)，路由表见 [LICENSING.md](./LICENSING.md)。

---

## 二十、NOTICE 合规声明

第三方依赖均为 MIT / Apache-2.0 / BSD / ISC / Unicode-3.0，明细与商标声明见 [NOTICE](./NOTICE)。

---

## 相关文件

- 变更记录：[`CHANGELOG.md`](./CHANGELOG.md)
- 安全策略 CSP 与威胁模型：[`docs/CSP.md`](./docs/CSP.md)
- 门禁规则（合入前必过项）：[`docs/gatekeeping.md`](./docs/gatekeeping.md)
- 手册卡片（面向使用者的分步指引）：[`docs/manual-cards.md`](./docs/manual-cards.md)
- 许可分层路由：[`LICENSING.md`](./LICENSING.md) · 第三方组件：[`NOTICE`](./NOTICE)
- English version: [`README_EN.md`](./README_EN.md)
