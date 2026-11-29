[简体中文](README.md) | [English](README_EN.md)

# Relax

**Description**: `悠然 Relax：面向家庭的聊天、日程、相册与网盘——装在家中常开的电脑上，每位家庭成员用手机接入，消息、照片、日程与文件只存在这台电脑里，不经过任何云。 | Relax: chat, calendar, albums and file storage for the household — runs on the always-on home computer, every family member joins from a phone, nothing goes through a cloud.`

**Topics**: `android` `axum` `calendar` `family` `family-chat` `file-sharing` `home-cloud` `home-server` `household` `instant-messaging` `local-first` `nas-alternative` `no-cloud` `photo-album` `privacy` `react` `rust` `self-hosted` `sqlite` `tauri`

![Status](https://img.shields.io/badge/status-early%20development-yellow?style=flat-square)
![Rust](https://img.shields.io/badge/rust-2021-b7410e?style=flat-square&logo=rust&logoColor=white)
![Tauri](https://img.shields.io/badge/tauri-2-24c8db?style=flat-square&logo=tauri&logoColor=white)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2F%20MIT-blue?style=flat-square)](./LICENSE)

Chat, calendar, albums and file storage for the household: installed on the always-on computer at home, every family member connects from a phone, and messages, photos, schedules and files stay on that machine, never through a cloud.

> **Current state: early development.** The server route skeleton (auth, sync, chat, announcements, news, schedules, files, albums, routines, audit) is in place; the business loop is incomplete. The Android client is unreleased, there is no APK, and no on-device acceptance has been done.

[Quick Start](#8-quick-start) · [Installation](#7-installation-and-deployment) · [Core Features](#3-core-features) · [Certificates](#95-certificates) · [Tunnels](#96-tunnels) · [Backup and Restore](#97-backup-and-restore) · [Error Codes](#104-error-and-exit-codes) · [Known Issues](#15-known-issues-and-limitations) · [Licence](#19-copyright-and-licence)

---

## 1. Name and Positioning

**What it is**: a household collaboration service running on the always-on computer at home — group chat, announcements, news aggregation, shared schedules, files and photo backup. The whole family joins from phones; data never leaves the house.

**One-sentence positioning**: a single-host, single-process self-hosted household server that gathers chat, schedules, file storage and albums into one home computer.

**What it is not**:

- Not a cloud service — no hosted version, no multi-tenancy, no horizontal scaling.
- Not a public community — no public sign-up, invitation codes only.
- Not an iOS app — one complete Android path only.

| Item | Value |
|---|---|
| Version | `0.1.0` (in development, no standalone `CHANGELOG.md` yet) |
| Maintenance | Active, single maintainer |
| Default branch | `main` |
| Licence | Apache-2.0 (code) + MIT (docs and contracts) |
| Server platforms | macOS / Linux |
| Client platform | Android API 24+ |

---

## 2. Introduction

Family communication is scattered across several IMs, calendars, cloud drives, and photo services: messages sit on someone else's server, photos are uploaded to someone else's cloud, and schedules are kept separately. Relax fixes that by **bringing a family's chat, announcements, news, schedules, files, and photos onto one home computer**, accessed from Android clients, with data never leaving the house.

**Core idea**: a single-process, single-host server (`cargo run -p relax-server`) owns all data and business logic; clients only render and call. Business logic lives entirely in Rust — the frontend may not make network requests, touch SQLite, or persist tokens, so "data sovereignty" is guaranteed by architecture rather than by promise.

> This repository is at **scaffold stage**: the workspace, contracts, data-model drafts, and frontend skeleton are in place, while server and client logic are still being built. This README describes the target shape and the constraints already in place; unimplemented capabilities are explicitly labeled below.

**When it fits**

- A household or small group of 3–10 people that wants chat, schedules, files, and photos in one place.
- A home with an always-on computer that can accept LAN access or a self-hosted tunnel.
- Anyone who cares about data sovereignty and does not want family photos and conversations in a third-party cloud.

**When it does not fit**

- iPhone users: the project targets Android only and does not cover iOS.
- A public community with open registration: there is no public sign-up endpoint.
- Multi-region, horizontally scaled deployments: the design target is one host, one process.

### Strengths and Limits

**Strengths**

| Strength | Detail | Verification |
| --- | --- | --- |
| Data stays home | Data lives only on the home computer and backup media | LAN still works with the WAN off |
| Business logic in Rust | Frontend only renders and calls `invoke()` | `cargo xtask check-ui` static gate |
| Offline-capable | Messages queue in an outbox and submit idempotently | Speak offline, reconnect, `opId` dedupes |
| Restorable | Backups carry a manifest and sha256; four counts match after restore | `relax doctor` / restore preview |

**Limits**

| Limit | Scope | Workaround |
| --- | --- | --- |
| Android only | iPhone users cannot use it | Use an existing IM for notifications |
| Needs your own server | No hosted version | Any always-on computer works |
| Still scaffold | Business logic incomplete | Not for daily use yet |

## 3. Core Features

Target capabilities; **none are implemented at scaffold stage**:

- **Group chat**: text messages, @mentions, offline outbox, idempotent submission by `opId`, SSE realtime push.
- **Announcements**: publish, edit, delete; 30-day recycle bin with admin restore.
- **News aggregation**: manage sources, fetch on a schedule, display in the client.
- **Schedules**: family and personal routines, shared calendar, birthday reminders via `AlarmManager`.
- **Files and albums**: chunked upload, resumable transfer, SHA256 verification; automatic photo backup on charge + Wi-Fi with deduplication.
- **Roles and permissions**: OWNER / ADMIN / MEMBER / CHILD / GUEST, with a capability array issued by the server.
- **Operations**: `doctor`, `migrate`, `restore` commands and backup preview.

## 4. Core Characteristics

### Data-sovereign single-host architecture

- **Value**: family photos and conversations should not become a cloud provider's asset.
- **Implementation**: `crates/relax-server` runs axum + tokio in one process with a single `tokio-rusqlite` writer; data lives under local `data/`.
- **Difference**: no object storage or managed database; a backup is a directory copy plus a manifest.
- **Evidence**: architecture in section 2.1 of the development manual (single source: `/Users/ntars/Temp/开发手册/Relax-开发手册.md`); envelope and error codes in `contracts/`.

### Five locks keeping logic in Rust

- **Value**: a Tauri WebView can make requests natively; without constraints, "logic in Rust" degrades into a slogan.
- **Implementation**: call surface narrowed to `invoke()`, a static gate, runtime CSP, strict TypeScript, and zero frontend persistence.
- **Difference**: `cargo xtask check-ui` fails on banned symbols.
- **Evidence**: five locks in the manual section 2.2; gates in `docs/gatekeeping.md`.

### Offline-first idempotent sync

- **Value**: home networks are flaky; messages and uploads must not be lost or duplicated.
- **Implementation**: messages enter an outbox and submit idempotently by `opId`; chunked uploads retry only failed chunks.
- **Difference**: SSE reconnection triggers sync instead of polling.
- **Evidence**: sync contract in manual section 3.6; realtime channel in 3.8.

## 5. Design Details and Engineering Trade-offs

### Why Android only

- **Scenario**: household devices are predominantly Android; iOS needs another system-capability plugin.
- **Approach**: build Android first, with no iOS branch.
- **Reason**: finish one path well instead of shipping two half-done shells.

### Why a single writer

- **Scenario**: a household has low write concurrency but high consistency requirements.
- **Approach**: one `tokio-rusqlite` writer, reads from a pool.
- **Reason**: single-writer SQLite is simpler and more reliable; a household needs no sharding.

### Why no public registration

- **Scenario**: an open sign-up on a self-hosted service invites scanning and abuse.
- **Approach**: invitation codes only, public entry closed by default.
- **Reason**: a family service should minimize its attack surface.

## 6. Technology Stack and Dependencies

| Category | Technology | Version | Purpose |
| --- | --- | --- | --- |
| Runtime | Rust | 2021 edition | All business logic |
| Async runtime | tokio | 1.40+ | The only runtime in the project |
| HTTP server | axum | 0.7+ | Routing and middleware |
| Database | SQLite (rusqlite / tokio-rusqlite) | bundled | Local persistence |
| Desktop/mobile shell | Tauri | 2.x | Android shell and IPC |
| Frontend | React + TypeScript | strict mode | Render and `invoke()` only |
| Realtime | SSE | — | Server push |

Dependency details and licenses: see [NOTICE](./NOTICE); version ranges: `contracts/version-ranges.toml`.

## 7. Installation and Deployment

Requirements: Rust 2021 toolchain, Node.js 18+, and Tauri 2 Android build dependencies (Android SDK / NDK, API 24+).

```bash
git clone https://github.com/ntars/Relax.git
cd Relax
cargo build
```

Verify:

```bash
cargo test
```

Expected output:

```text
test result: ok.
```

No server package or Android APK yet; this is a scaffold. Upgrade: `git pull`. Uninstall: delete the directory and `data/`.

## 8. Quick Start

Minimal runnable example (current scaffold):

```bash
cd Relax
cargo run
```

Expected output:

```text
Hello, world!
```

Planned server start:

```bash
cargo run -p relax-server -- serve
```

## 9. Configuration

Configuration lives in `config.local.json` (template: `config.local.json.example`). Files containing secrets must be `0600` and must never be committed.

| Key | Type | Default | Required | Range | Purpose | Example |
|---|---|---|---|---|---|---|
| `listen.host` | string | `127.0.0.1` | No | valid host | Listen address. **`0.0.0.0` / `::` bare binding is refused** | `"127.0.0.1"` |
| `listen.port` | integer | `8443` (HTTPS) / `3000` (`--insecure-http`) | No | 1–65535 | Listen port | `8443` |
| `dataDir` | string | `data` | No | path | Root for database and attachments | `"data"` |
| `tunnelMode` | string | `none` | No | `none` / custom | Tunnel mode marker, used only for `doctor` hints | `"none"` |
| `feedAllowlist` | string[] | `[]` | No | URL list | SSRF allowlist for news fetching; anything else is rejected | `["https://example.com/feed.xml"]` |
| `backup.localDir` | string | `data/backups/local` | No | path | Local backup directory | — |
| `backup.offsiteDir` | string | `data/backups/offsite` | No | path | Offsite copy directory (used with `--offsite`) | — |
| `backup.dailyHour` | integer | `3` | No | 0–23 | Hour of the daily automatic backup | `3` |
| `secret` | string | empty | No | random string | Master secret. Empty means generated on first start | — |

**Environment variables** (override the config file):

| Variable | Purpose |
|---|---|
| `RELAX_DB_PATH` | Override the database path (default `data/relax.db`) |
| `RELAX_SECRET` | Inject the master secret (the fallback is for local development only) |
| `RELAX_MANUAL` | Point at the development manual for `cargo xtask check-docs` |

**Precedence**: environment variables > `config.local.json` > built-in defaults. **Hot reload**: not supported. Restart `relax serve` after changing config; after changing certificates rerun `gen-cert` and rebuild the APK.

### 9.5 Certificates

Relax uses a private CA plus a leaf certificate for HTTPS; clients trust only the embedded CA. Generate with:

```bash
cargo run --release -p relax-server --bin relax -- gen-cert \
  --out deploy/certs \
  --san relax.local --san 192.168.1.10 --san tunnel-hostname \
  --days 825
```

- **The SAN must cover every host the client actually reaches**: LAN IP, `relax.local`, the tunnel hostname. A missing entry surfaces on device as `3002 TLS_UNTRUSTED`, and the client does not retry.
- The CA and private keys (`*.key`) stay local and are **never committed** (already excluded by `.gitignore`); embed the CA into the client.
- `doctor` checks remaining certificate days (<30 is a warning) and SAN coverage. Rerun `gen-cert` and rebuild the APK before expiry.
- A certificate not issued by this CA makes the client report `3002` and stop retrying (security matrix item 8, verified by an actual run).

### 9.6 Tunnels

Design goal: the home computer stays on and is used directly on the LAN; external access goes through a user-built tunnel (Cloudflare Tunnel / frp / Tailscale, etc.). **Relax does not ship a tunnel service.**

- The client address is the tunnel's public host; that host must be in the certificate SAN, otherwise `3002`.
- The `doctor` tunnel-connectivity item is a warning (no automatic probing in the current version); confirm port reachability manually.
- When the tunnel drops, the client goes offline and messages enter the outbox; on recovery the SSE reconnect triggers sync with no message loss.
- Do not enable public sign-up at the public entry point (`6002 PUBLIC_SIGNUP_DISABLED`); a household service should minimise its attack surface.

### 9.7 Backup and Restore

**Backup**:

```bash
cargo run --release -p relax-server --bin relax -- backup --out /Volumes/backup/relax
# Offsite copy (optional, flagged separately in the report)
cargo run --release -p relax-server --bin relax -- backup --out /Volumes/backup/relax --offsite
```

The output directory holds a data copy plus `MANIFEST.json` and `SHA256SUMS`; when the report says `complete=false` there is always a non-empty `degraded` array (honesty invariant). Budget: 50 GiB on a real disk in ≤30 min (20% over counts as over budget, 50% over blocks release).

**Restore**:

```bash
# Verify only first (no data changes)
cargo run --release -p relax-server --bin relax -- restore --manifest /Volumes/backup/relax/MANIFEST.json --verify-only
# Restore for real
cargo run --release -p relax-server --bin relax -- restore --manifest /Volumes/backup/relax/MANIFEST.json --target data/relax.db
```

Restore recomputes all sha256 values; budget ≤45 min. The drill of deleting the database, restoring, and having family members regain access is a manual E3 card.

## 10. API and Module Reference

### 10.1 Uniform envelope

Every endpoint returns `{"ok": bool, "data": ..., "error": {...}}`; the contract source of truth is `contracts/api-envelope.schema.json`.

### 10.2 Route groups

| Prefix | Module | Notes |
|---|---|---|
| `/api/v1/health` | Health | Unauthenticated, returns `ok` |
| `/api/v1/auth` | Auth | Login, TOTP, device binding and revocation |
| `/api/v1/sync` | Sync | push / pull, idempotent by `opId` |
| `/api/v1/chat` | Chat | Text messages, @ mentions |
| `/api/v1/announcements` | Announcements | Publish / edit / delete, 30-day recycle bin |
| `/api/v1/news` | News aggregation | Source management, scheduled fetching |
| `/api/v1/schedules` | Schedules | Household and personal routines, shared calendar |
| `/api/v1/files` | Files | Chunked upload, resume, SHA256 verification |
| `/api/v1/albums` | Albums | Photo backup and de-duplication |
| `/api/v1/routines` | Routines | Recurring tasks |
| `/api/v1/audit` | Audit | OWNER-accessible |

### 10.3 Realtime channel

SSE (Server-Sent Events). A reconnect triggers one full sync; an expired cursor returns `3004 CURSOR_EXPIRED` and the client must resync from scratch.

### 10.4 Error and exit codes

Error codes are a stable contract; the source of truth is `contracts/error-codes.json` (39 entries, including `1300` user cancelled). The frontend copy is generated into `ui/src/gen/error-codes.ts`, and `cargo xtask acceptance --honesty` checks cross-side consistency.

| Code | Name | HTTP | User action |
| --- | --- | --- | --- |
| 1001 | UNAUTHENTICATED | 401 | Sign in again |
| 1002 | BAD_CREDENTIALS | 401 | Check the password |
| 1003 | TOTP_REQUIRED | 401 | Enter the code |
| 1004 | TOTP_INVALID | 401 | Re-enter |
| 1005 | INVITE_INVALID | 400 | Ask an admin for a new code |
| 1006 | FORBIDDEN | 403 | Contact an admin |
| 1007 | LOCKED | 423 | Retry after 15 minutes |
| 1008 | DEVICE_REVOKED | 403 | Rebind the device |
| 2001 | MISSING_PARAM | 400 | Check the request |
| 2002 | INVALID_PARAM | 400 | Check the request |
| 2003 | NOT_FOUND | 404 | Refresh the list |
| 2004 | VERSION_CONFLICT | 409 | Refresh and retry |
| 2005 | IDEMPOTENCY_CONFLICT | 409 | Do not reuse `opId` |
| 2006 | QUOTA_EXCEEDED | 413 | Clean up files or contact an admin |
| 2007 | UNSUPPORTED_MEDIA | 415 | Change format |
| 2008 | FOLDER_NOT_EMPTY | 409 | Empty it first |
| 3001 | SERVER_UNREACHABLE | 503 | Check network / tunnel |
| 3002 | TLS_UNTRUSTED | 495 | Reinstall the certificate or APK (no retry) |
| 3003 | CONTRACT_MISMATCH | 426 | Upgrade APK or server (no retry) |
| 3004 | CURSOR_EXPIRED | 410 | Full resync |
| 3005 | UPLOAD_INTERRUPTED | 409 | Resume |
| 3006 | CHUNK_SHA_MISMATCH | 400 | Re-upload that chunk |
| 4001 | ALREADY_DELETED | 410 | Restore from the recycle bin |
| 4002 | SCHEDULE_CONFLICT | 409 | Change the time |
| 4003 | OCCURRENCE_EXPIRED | 410 | Ignore |
| 4004 | FEED_UNREACHABLE | 502 | Admin checks the source |
| 4005 | LUNAR_OUT_OF_RANGE | 400 | Use the Gregorian date |
| 5001 | DB_ERROR | 500 | Check `doctor` logs |
| 5002 | STORAGE_WRITE_FAILED | 500 | Check disk space |
| 5003 | PUSH_FAILED | 502 | Retried automatically after reconnect |
| 5004 | BACKUP_FAILED | 500 | Check the report's `degraded` |
| 5005 | FEED_PARSE_FAILED | 502 | Admin switches the source |
| 5006 | CONFIG_MISSING | 500 | Run `doctor` |
| 6001 | PLATFORM_UNSUPPORTED | 501 | Use the Android client |
| 6002 | PUBLIC_SIGNUP_DISABLED | 403 | Use an invitation code |
| 6003 | EXTERNAL_SHARE_DISABLED | 403 | Household-internal use only |
| 6004 | FEATURE_NOT_ENABLED | 501 | See the deferred list |
| 6005 | WEBVIEW_TOO_OLD | 501 | Update Android System WebView |
| 1300 | USER_CANCELLED | 499 | — |

Exit codes: `0` success / `1` unclassified / `2` bad input / `3` not implemented / `4` unsupported / `5` missing dependency / `6` build or migration failure / `7` validation failure / `130` interrupted.

### 10.5 Rate limits and quotas

| Item | Policy |
|---|---|
| TOTP failures | Locked after 5, `1007 LOCKED`, auto-unlock after 15 minutes |
| Single file size | Over the limit returns `2006 QUOTA_EXCEEDED` |
| News fetching | Only domains in `feedAllowlist`; anything else is `2002` |
| Public sign-up | Permanently disabled, `6002 PUBLIC_SIGNUP_DISABLED` |

## 11. Project Layout

```text
Relax/
├── crates/                     Six crates
│   ├── relax-core/             Domain model: calendar, lunar, RRULE, validation, reports
│   ├── relax-contracts/        Contract types (one per contracts/*.json)
│   ├── relax-contract/         Contract validation
│   ├── relax-server/           Server: axum + tokio, single process
│   │   └── src/modules/        admin / announcements / audit / chat / files
│   │                           news / notifications / restore / routines
│   │                           schedules / sync
│   ├── relax-client/           Client logic
│   └── relax-xtask/            Gates: check-ui / check-docs / check-gen /
│                               check-version / check-size / check-no-skips
├── src-tauri/                  Tauri 2 shell (Android)
├── ui/                         React + TypeScript frontend
│   └── src/gen/                Contract-generated TS (never hand-edited)
├── contracts/                  13 contract JSON files + version-ranges.toml
├── migrations/                 SQLite schema migrations
├── deploy/                     launchd autostart, certificates, tunnel notes
├── docs/                       CSP.md / gatekeeping.md / manual-cards.md
├── artefacts/                  Build and acceptance artifacts (perf.json / BASELINE.md)
├── xtask/                      xtask entry point
├── plugins/                    Capability plugins
└── config.local.json.example   Configuration template
```

| Layer | Responsibility | Excludes |
|---|---|---|
| `crates/relax-server` | All business logic and data | Any frontend code |
| `crates/relax-core` | Pure domain computation, no IO | Database and HTTP |
| `ui/` | Render plus `invoke()` only | Network requests, SQLite, token persistence |
| `contracts/` | Single source of truth for cross-side contracts | Hand-written copies |
| `src-tauri/` | Android shell and IPC | Business logic |

## 12. Performance

`cargo xtask perf` runs four sync benchmarks and writes `artefacts/perf.json` (including env, machine and OS info). Of the six budgets, the on-device items (cold start, RSS, battery, backup throughput, APK size, SSE 10 min) are honestly marked `need_e3` rather than fabricated. Release measurements below are reference values; `artefacts/perf.json` is authoritative:

| Metric | Measured | Budget |
| --- | --- | --- |
| Read P95 (list 20 of 50k rows) | ~0.01 ms | ≤150 ms |
| Write P95 (transaction + applied_ops) | ~0.02 ms | ≤300 ms |
| push 200 ops | ~3 ms | ≤2 s |
| pull 1000 changes (200×5 pages) | ~4 ms | ≤3 s |

Close build processes before measuring, use a production-scale DB, and record the machine model and OS version in `artefacts/BASELINE.md`.


## 13. Security and Privacy

Data collection: no analytics; all data lives in `data/` and on backup media.

Transport: HTTPS via rustls, trusting only an embedded private CA; no public registration.

Permission model: OWNER / ADMIN / MEMBER / CHILD / GUEST; capability checks happen once in server middleware.

Known risk: the self-signed certificate must be provisioned on clients; a lost device needs Owner revocation.

Reporting: <ntars@qq.com>.

## 14. Compatibility

| Dimension | Supported | Verified |
| --- | --- | --- |
| OS | Server: macOS / Linux; client: Android API 24+ | Scaffold builds |
| Runtime | Rust 2021 | Yes |
| Browser | Tauri WebView only | — |
| Database | SQLite (bundled) | Planned |

Not supported: iOS, public multi-tenant hosting, horizontally scaled clusters.

## 15. Known Issues and Limitations

**Known issues**

| Issue | Scope | Workaround | Tracker |
| --- | --- | --- | --- |
| Business loop incomplete | All modules | Use the routes that exist; the rest is tracked in the roadmap | Development manual (outside the repo): `/Users/ntars/Temp/开发手册/Relax-开发手册.md` |

**Current limitations**: the server route skeletons for authentication, sync, chat, announcements, news, schedules, files, photos, routines and audit are in place, but the business loop is unfinished; the Android client is unreleased, there is no APK, and no real-device acceptance has been done.

**Unimplemented**

| Feature | Reason | Status |
| --- | --- | --- |
| Chat and sync | Scaffold stage | Scheduled |
| File/photo upload | Scaffold stage | Scheduled |
| Backup and restore | Scaffold stage | Scheduled |
| Android system plugin | Scaffold stage | Scheduled |

## 16. Changelog

Versioning follows Semantic Versioning and Keep a Changelog. `0.1.0` is the scaffold version; there is no `CHANGELOG.md` yet.

## 17. Roadmap

> The following are plans, not delivery commitments; the actual scope follows release records.

| Item | Status | Target |
| --- | --- | --- |
| Server identity, devices, and sync | Planned | 0.1.0 |
| Group chat, announcements, SSE | Planned | 0.1.0 |
| File and photo upload | Planned | 0.2.0 |
| Backup, restore, and audit | Planned | 0.2.0 |

## 18. Contributing

- Setup: install Rust 2021, Node.js 18+, Tauri 2, and Android build dependencies.
- Branching: feature branches off `main`.
- Commits: Conventional Commits with a descriptive subject.
- PRs: one change per PR; `cargo test` and `cargo xtask check-ui` green.
- Conduct: contract changes must follow the five-step process; no divergent copies.

## 19. Copyright and Licence

Copyright © 2026 Ntarstudio. Licensed under Apache-2.0 / MIT.

Licenses are layered by directory: code under Apache-2.0, docs and contracts under MIT. See [LICENSE](./LICENSE) and [LICENSE-MIT](./LICENSE-MIT); the mapping is in [LICENSING.md](./LICENSING.md).

---

## 20. NOTICE Compliance

Third-party dependencies are all MIT / Apache-2.0 / BSD / ISC / Unicode-3.0. Full details and trademark notices are in [NOTICE](./NOTICE).

**This chapter does not replace the NOTICE file.**

---

## Related Files

- Changelog: [`CHANGELOG.md`](./CHANGELOG.md)
- Security policy, CSP and threat model: [`docs/CSP.md`](./docs/CSP.md)
- Gatekeeping rules (must pass before merge): [`docs/gatekeeping.md`](./docs/gatekeeping.md)
- Manual cards (step-by-step guide for users): [`docs/manual-cards.md`](./docs/manual-cards.md)
- Licence layering and routing: [`LICENSING.md`](./LICENSING.md) · Third-party components: [`NOTICE`](./NOTICE)
- Chinese version: [`README.md`](./README.md)
