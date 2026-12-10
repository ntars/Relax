[简体中文](README.md) | [English](README_EN.md)

# Relax

**Description**: `Relax: chat, calendar, albums and files for the household, self-hosted on your own computer with no cloud involved.`

**Topics**: `android` `axum` `calendar` `family` `family-chat` `file-sharing` `home-cloud` `home-server` `household` `instant-messaging` `local-first` `nas-alternative` `no-cloud` `photo-album` `privacy` `rust` `self-hosted` `sqlite` `flutter`

![Status](https://img.shields.io/badge/status-M0-M7%20auto%20done-blue?style=flat-square)
![Rust](https://img.shields.io/badge/rust-2021-b7410e?style=flat-square&logo=rust&logoColor=white)
![Flutter](https://img.shields.io/badge/flutter-3.50-blue?style=flat-square&logo=flutter&logoColor=white)
[![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](./LICENSE)

Chat, calendar, albums and file storage for the household: installed on the always-on computer at home, every family member connects from a phone, and messages, photos, schedules and files stay on that machine, never through a cloud.

> **Current state: `0.1.0`, G-26 migration complete.** The Rust server and the Flutter clients are connected to real business data: `cargo xtask ci` 11 gates PASS / 348 tests, `flutter test` 202 passed, `test_live/nine_screens_live_test.dart` 10 passed, `flutter build web --release` succeeds, and the Android debug APK contains both ABIs. All automated M0–M7 cards are done; nine manual cards covering release signing, on-device upgrade and family onboarding remain. See `PROGRESS.md`.

[Quick Start](#8-quick-start) · [Installation](#7-installation-and-deployment) · [Core Features](#3-core-features) · [Certificates](#95-certificates) · [Tunnels](#96-tunnels) · [Backup and Restore](#97-backup-and-restore) · [Known Issues](#15-known-issues-and-limitations) · [Licence](#19-copyright-and-licence)

---

## 1. Name and Positioning

**What it is**: a household collaboration service running on the always-on computer at home — group chat, announcements, news aggregation, shared schedules, files and photo backup. The whole family joins from phones; data never leaves the house.

**One-sentence positioning**: a single-host, single-process self-hosted household server that gathers chat, schedules, file storage and albums into one home computer.

**What it is not**:

- Not a cloud service — no hosted version, no multi-tenancy, no horizontal scaling.
- Not a public community — no public sign-up, invitation codes only.
- Not a cloud drive replacement for the open internet — it is designed for one household.

| Item | Value |
|---|---|
| Version | `0.1.0` (automated M0–M7 cards done; release and on-device items await manual cards) |
| Maintenance | Active, single maintainer |
| Default branch | `main` |
| Licence | MIT |
| Server platforms | macOS / Linux |
| Client platforms | Flutter: Android API 24+ · iOS 15+ · Windows 10+ · macOS 12+ · Linux (glibc 2.31+) · Web (Chrome/Edge 100+) |

---

## 2. Introduction

Family communication is scattered across IMs, calendars, cloud drives and photo services. Relax brings chat, announcements, news, schedules, files and photos onto one home computer, accessed from Flutter clients, with data never leaving the house.

**Core idea**: a single-process, single-host server (`relax serve`) owns all data and business logic; clients only render and call. Business logic lives entirely in Rust — the frontend may not make network requests, touch SQLite, or persist tokens. Data sovereignty is guaranteed by architecture, not by promise.

> The server modules for auth, sync, chat, announcements, news, schedules, files, albums, routines and audit use real DB queries and writes. The security matrix has 11 checked cases; six performance budgets are declared, with four sync items measured. The Android debug APK contains both ABIs; release signing and on-device acceptance are E3 manual cards.

**When it fits**

- A household or small group of 3–10 people that wants chat, schedules, files and photos in one place.
- A home with an always-on computer that can accept LAN access or a self-hosted tunnel.
- Anyone who cares about data sovereignty and does not want family photos and conversations in a third-party cloud.

**When it does not fit**

- Public sign-up: there is no public registration endpoint.
- Multi-region or horizontally scaled deployments: the design target is one host, one process.

### Strengths and Limits

| Strength | Detail | Verification |
|---|---|---|
| Data stays home | Data lives only on the home computer and backup media | Disconnect the WAN; the LAN still works |
| Business logic in Rust | Flutter clients render and call through FFI | `cargo xtask ci` 11 gates PASS |
| Offline-capable | Messages queue in an outbox and submit idempotently | Send offline, reconnect, `opId` dedupes |
| Restorable | Backups carry a manifest and sha256; four counts match after restore | `relax doctor` / restore preview |

| Limit | Scope | Workaround |
|---|---|---|
| On-device steps are manual | Upgrade, battery and SSE checks need real hardware | Follow the E3 cards |
| Web does not pin certificates | Browsers do not expose a custom trust chain | Desktop/mobile use FFI with the embedded CA |

---

## 3. Core Features

- **Group chat**: text messages, @ mentions, offline outbox, idempotent submission by `opId`, SSE realtime push.
- **Announcements**: publish, edit, delete; 30-day recycle bin and administrator restore.
- **News aggregation**: source management, scheduled fetching, client display.
- **Schedules**: household and personal routines, shared calendar, birthday reminders.
- **Files and albums**: chunked upload, resumable transfer, SHA256 verification; photo backup with deduplication.
- **Roles and permissions**: OWNER / ADMIN / MEMBER / CHILD / GUEST; server middleware checks `contracts/capabilities.json`.
- **Operations**: `doctor`, `migrate`, `backup`, `restore` and backup preview.

---

## 4. Core Characteristics

### Data-sovereign single-host architecture

- **Value**: family photos and conversations should not become a cloud provider's asset.
- **Implementation**: `crates/relax-server` runs axum + tokio in one process with a single writer; data lives under local `data/`.
- **Difference**: no object storage or managed database; a backup is a directory copy plus a manifest.
- **Evidence**: `crates/relax-server/src/db.rs`, `contracts/`.

### Five locks keeping logic in Rust

- **Value**: Flutter clients can open sockets naturally; without constraints, "logic in Rust" degrades into a slogan.
- **Implementation**: FFI calls are confined to `lib/data/`; static gates (`check-flutter`), Dart strict mode, and zero frontend persistence complete the boundary.
- **Evidence**: `cargo xtask ci` fails on banned symbols; `app/analysis_options.yaml`.

### Offline-first idempotent sync

- **Value**: home networks are flaky; messages and uploads must not be lost or duplicated.
- **Implementation**: messages enter an outbox and submit idempotently by `opId`; chunked uploads retry only failed chunks; SSE reconnect triggers sync.
- **Evidence**: `crates/relax-server/src/modules/sync/`, `crates/relax-server/tests/security.rs`.

---

## 5. Design Details and Engineering Trade-offs

### Why Flutter for every client

Household devices are diverse (Android / iOS / Windows / macOS / Linux / Web). Flutter covers all of them with one codebase; the server stays unchanged.

### Why a single writer

Household write concurrency is low but consistency requirements are high. Single-writer SQLite is simpler and more reliable; sharding solves a problem this project does not have.

### Why no public registration

Open sign-up on a self-hosted service invites scanning and abuse. Invitation codes only; the public entry stays closed.

---

## 6. Technology Stack and Dependencies

| Category | Technology | Version | Purpose |
|---|---|---|---|
| Runtime | Rust | 2021 edition | All business logic |
| Async runtime | tokio | 1.40+ | The only runtime in the project |
| HTTP server | axum | 0.7+ | Routing and middleware |
| Database | SQLite (rusqlite) | bundled | Local persistence |
| FFI bridge | flutter_rust_bridge | latest | Rust ↔ Dart calls |
| Client framework | Flutter | 3.50+ | All six client targets |
| Realtime channel | SSE | — | Server push |

Dependency details and licences: [THIRD-PARTY.md](./THIRD-PARTY.md); version ranges: `contracts/version-ranges.toml`.

---

## 7. Installation and Deployment

### Server (macOS launchd user agent)

```bash
bash deploy/launchd/install.sh
launchctl print gui/$(id -u)/dev.relax.server
```

Uninstall (stops the service; data is preserved):

```bash
bash deploy/launchd/uninstall.sh
```

### Server (manual foreground)

```bash
cargo run --release -p relax-server --bin relax -- serve --host 127.0.0.1 --port 8443
cargo run --release -p relax-server --bin relax -- serve --insecure-http --host 127.0.0.1 --port 3000
```

Migrations run through `relax migrate [--db PATH]`; `relax serve` ensures the schema is ready. Exit codes: `0` success / `2` bad input / `5` missing certificate / `6` bind failure.

### Flutter clients

Flutter builds cover Windows / macOS / Linux / Android / iOS / Web. Release artifacts come from `cargo xtask release --sign` (two APKs + tar.gz + `SHA256SUMS` + `MANIFEST.json`) under `artefacts/`. The versionCode source of truth is `app/pubspec.yaml`; use `cargo xtask apk-upgrade-check` before upgrading.

### Upgrade and uninstall

- Upgrade: `git pull` → rebuild → reinstall the server; upgrade clients with incrementing versionCode.
- Uninstall: `bash deploy/launchd/uninstall.sh`; data remains in `~/relax/`.
- Complete removal is manual and irreversible: `rm -rf ~/relax` plus backup copies.

---

## 8. Quick Start

```bash
git clone https://github.com/ntars/Relax.git
cd Relax
cargo build --release
cargo run --release -p relax-server --bin relax -- serve
```

The server listens on `127.0.0.1:8443` with HTTPS by default. Certificates come from `deploy/certs/server.pem` and `server.key`. Bare `0.0.0.0` / `::` binding is refused. Missing certificates cause exit code 5.

```bash
curl -sk https://127.0.0.1:8443/api/v1/health
# ok
```

Use `--insecure-http` only for local debugging on port 3000; never expose it. Twelve-item doctor report:

```bash
cargo run --release -p relax-server --bin relax -- doctor
cargo run --release -p relax-server --bin relax -- doctor --json
```

---

## 9. Configuration

Configuration lives in `config.local.json` (template: `config.local.json.example`). Secret-bearing files must be `0600` and never committed.

| Key | Type | Default | Purpose |
|---|---|---|---|
| `listen.host` | string | `127.0.0.1` | Listen address; bare `0.0.0.0` / `::` is refused |
| `listen.port` | integer | `8443` / `3000` | HTTPS / insecure local port |
| `dataDir` | string | `data` | Database and attachment root |
| `tunnelMode` | string | `none` | Tunnel marker used in `doctor` hints |
| `feedAllowlist` | string[] | `[]` | SSRF allowlist for news fetching |
| `backup.localDir` | string | `data/backups/local` | Local backup directory |
| `backup.offsiteDir` | string | `data/backups/offsite` | Offsite copy directory |
| `backup.dailyHour` | integer | `3` | Daily backup hour |
| `secret` | string | empty | Master secret; empty means generated on first start |

Environment overrides: `RELAX_DB_PATH`, `RELAX_SECRET`, `RELAX_MANUAL`. Precedence: environment > config file > defaults. Hot reload: no; restart after changes.

### 9.5 Certificates

Relax uses a private CA plus a leaf certificate; clients trust only the embedded CA.

```bash
cargo run --release -p relax-server --bin relax -- gen-cert \
  --out deploy/certs \
  --san relax.local --san 192.168.1.10 --san tunnel-hostname \
  --days 825
```

SAN must cover every host a client reaches. A missing host surfaces as `3002 TLS_UNTRUSTED`, and the client does not retry. CA and private keys stay local and are never committed.

### 9.6 Tunnels

Relax does not ship a tunnel service. Use Cloudflare Tunnel, frp, Tailscale or another self-managed tunnel. The public host must be in the certificate SAN. `doctor` currently marks tunnel connectivity as a manual yellow item.

### 9.7 Backup and Restore

```bash
cargo run --release -p relax-server --bin relax -- backup --out /Volumes/backup/relax
cargo run --release -p relax-server --bin relax -- restore \
  --manifest /Volumes/backup/relax/MANIFEST.json --verify-only
```

Backups contain a data copy, `MANIFEST.json` and `SHA256SUMS`. A `complete=false` report always has a non-empty `degraded` array. The delete-database → restore → family-access drill is an E3 manual card.

---

## 10. API and Module Reference

### 10.1 Uniform envelope

Every endpoint returns `{"ok": bool, "data": ..., "error": {...}}`. The contract source of truth is `contracts/api-envelope.schema.json`.

### 10.2 Route groups

| Prefix | Module | Notes |
|---|---|---|
| `/api/v1/health` | Health | Unauthenticated, returns `ok` |
| `/api/v1/auth` | Auth | Login, TOTP, device binding and revocation |
| `/api/v1/sync` | Sync | push / pull, idempotent by `opId` |
| `/api/v1/chat` | Chat | Text messages, @ mentions |
| `/api/v1/announcements` | Announcements | Publish / edit / delete, recycle bin |
| `/api/v1/news` | News | Source management and scheduled fetching |
| `/api/v1/schedules` | Schedules | Household and personal schedules |
| `/api/v1/files` | Files | Chunked upload, resume, SHA256 |
| `/api/v1/albums` | Albums | Photo backup and deduplication |
| `/api/v1/routines` | Routines | Recurring tasks |
| `/api/v1/audit` | Audit | OWNER-accessible |

### 10.3 Realtime channel

SSE. Reconnect triggers a full sync. An expired cursor returns `3004 CURSOR_EXPIRED`.

### 10.4 Error and exit codes

`contracts/error-codes.json` is the source of truth: 39 stable codes including `1300` user cancelled. Flutter receives generated code under `app/lib/contract/error_codes.dart`; `cargo xtask acceptance --honesty` checks cross-side consistency.

Exit codes: `0` success / `1` unclassified / `2` bad input / `3` not implemented / `4` unsupported / `5` missing dependency / `6` build or migration failure / `7` validation failure / `130` interrupted.

### 10.5 Rate limits and quotas

TOTP failures lock the account for 15 minutes (`1007 LOCKED`). Oversized uploads return `2006 QUOTA_EXCEEDED`. News fetching only accepts `feedAllowlist` domains. Public sign-up is permanently disabled (`6002`).

---

## 11. Project Layout

```text
Relax/
├── crates/                  relax-core / relax-contracts / relax-server / relax-client / relax-xtask
├── rust/relax-ffi/          FFI bridge around core and client
├── app/                     Flutter clients (Android / iOS / Windows / macOS / Linux / Web)
├── contracts/               13 contract JSON files + version-ranges.toml
├── migrations/              SQLite schema migrations
├── deploy/                  launchd, certificates, tunnel notes
├── docs/                    CSP / gatekeeping / manual cards
├── artefacts/               perf.json, BASELINE.md and release artifacts
└── config.local.json.example
```

| Layer | Responsibility | Excludes |
|---|---|---|
| `crates/relax-server` | All business logic and data | Any frontend code |
| `crates/relax-core` | Pure domain computation, no IO | Database and HTTP |
| `app/` | Flutter clients | Network requests, SQLite, token persistence |
| `contracts/` | Cross-side contract source of truth | Hand-written copies |

---

## 12. Performance

`cargo xtask perf` measures four sync cases and writes `artefacts/perf.json`. On-device items (cold start, RSS, battery, backup throughput, APK size, SSE 10 min) are marked `need_e3` rather than fabricated.

| Metric | Measured | Budget |
|---|---|---|
| Read P95 (20 of 50k rows) | ~0.01 ms | ≤150 ms |
| Write P95 (transaction + applied_ops) | ~0.02 ms | ≤300 ms |
| push 200 ops | ~3 ms | ≤2 s |
| pull 1000 changes | ~4 ms | ≤3 s |

---

## 13. Security and Privacy

No analytics. All data lives in `data/` and backup media. Transport uses rustls HTTPS with an embedded private CA. OWNER / ADMIN / MEMBER / CHILD / GUEST permissions are checked in server middleware.

`cargo xtask security` runs 11 matrix cases: 403/1006, revoked devices 1008, TOTP lockout 1007, idempotency conflict 2005, path traversal, feed SSRF 2002, untrusted certificate 3002 without retry, missing key 2001, old contract 3003, chunk SHA mismatch 3006 with retry.

Report vulnerabilities to <ntars@qq.com>.

---

## 14. Compatibility

| Dimension | Supported |
|---|---|
| Server | macOS / Linux |
| Clients | Flutter: Android API 24+ · iOS 15+ · Windows 10+ · macOS 12+ · Linux (glibc 2.31+) · Web (Chrome/Edge 100+) |
| Database | SQLite (bundled) |

Not supported: public multi-tenant hosting and horizontally scaled clusters.

---

## 15. Known Issues and Limitations

- Release signing requires a keystore outside the repository; debug-signed APKs are not release artifacts.
- On-device upgrade, battery and SSE 10-minute checks are E3 manual cards.
- Doctor's tunnel connectivity item is yellow; confirm port reachability manually.
- Web does not pin certificates; the login page states this explicitly.
- The backup 50 GiB / restore 45 min budgets and remaining performance budgets await E3 measurement.

### 15.1 Operational rule

S0 means data corruption reported as success, permission bypass, semantic error in a contract code, or data loss after restore. S0 gets immediate response and a 24-hour patch. S1 blocks the next release. Submit doctor JSON, trace ID/timestamp/client/server versions and a redacted log excerpt with every report.

---

## 16. Changelog

Versioning follows Semantic Versioning and Keep a Changelog. `0.1.0` is the current version; automated cards are closed, and `PROGRESS.md` tracks manual cards and evidence. There is no standalone `CHANGELOG.md` yet.

---

## 17. Roadmap

> Plans, not delivery commitments.

| Item | Status | Target |
|---|---|---|
| Chat and schedule business loop | Code complete; on-device and family checks are manual cards | 0.2.0 |
| Photo backup deduplication | Code landed; charge + Wi-Fi trigger awaits device verification | 0.2.0 |
| Android release APK | Awaiting keystore and signing | 0.3.0 |
| On-device upgrade / battery / SSE 10 min | Not started (E3) | 0.3.0 |
| `doctor` tunnel auto-probe | Not started; currently a yellow item | 0.3.0 |
| Backup 50 GiB / restore 45 min measurement | Not started (E3) | 0.3.0 |
| Remaining four performance budgets | Not started (E3) | 0.4.0 |
| iOS / macOS / Windows native build verification | Not started (needs full Xcode) | 0.3.0 |

---

## 18. Contributing

- Environment: Rust 2021, Flutter 3.50+.
- Branch: feature branches from `main`; Conventional Commits.
- PR: one change per PR; `cargo test` and `cargo xtask ci` must pass.
- Contracts: changes follow the five-step process; no divergent copies.

---

## 19. Copyright and Licence

Copyright © 2026 Ntarstudio. Licensed under the MIT License. The MIT licence applies uniformly to all code, docs and contracts — no per-directory split, no second licence. See [LICENSE](./LICENSE).

---

## 20. Third-Party Components and Trademark Notice

Third-party dependencies are MIT / Apache-2.0 / BSD / ISC / Unicode-3.0. Full details and trademark notices are in [THIRD-PARTY.md](./THIRD-PARTY.md).

---

## Related Files

- Progress and evidence: [`PROGRESS.md`](./PROGRESS.md)
- Security policy and threat model: [`docs/CSP.md`](./docs/CSP.md)
- Gatekeeping rules: [`docs/gatekeeping.md`](./docs/gatekeeping.md)
- Manual cards: [`docs/manual-cards.md`](./docs/manual-cards.md)
- Licence text: [`LICENSE`](./LICENSE) · Third parties and trademark: [`THIRD-PARTY.md`](./THIRD-PARTY.md)
- Chinese version: [`README.md`](./README.md)
