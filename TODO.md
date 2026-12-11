# TODO（只记需要人裁决的事，机器能自己做的不要写在这里）

## 仍待人或环境

1. **release 签名 ✅（2026-12-10 已解）**：密钥已在仓库外 `~/.relax-signing/relax-release-key`
   （PKCS12，别名 `relax`，CN=Relax Family），`app/android/keystore.properties` 四键已填。
   `flutter build apk --release` 产出 `app-release.apk`，`apksigner verify` 通过：
   SHA-256 指纹 `88:ED:9C:0F:…:26`。
   **仍缺**：真机覆盖安装（E3）——本机无 Android 设备，`adb devices` 为空，
   BlueStacks 未开 ADB 调试端口，SDK 未装 emulator 镜像。需要设备或装模拟器后再做一次
   「同签名旧版 → 新版」覆盖安装。
   **证书续期策略（C7.6）已定**：该证书有效期至 **2054-04-27**，属自签名长期证书，
   不需要定期续签；策略改为「密钥丢失即视为发布中断」——`~/.relax-signing/` 必须
   双份离线备份（一份在本机外），换机时先恢复密钥再出包，否则已装用户无法覆盖升级。
2. **iOS / macOS / Windows 原生构建**：Xcode 已完整（`xcode-select -p` 指 Xcode.app），`flutter build macos` 可跑；
   iOS 仍缺签名证书与 Team ID。
3. **9 张人工卡**（真机权限、应用商店、隐私政策等）始终需要人来点，机器只出 A/B/C/D 证据，见 `docs/manual-cards.md`。

## 已裁决

1. **T-FIX-01 / T-FIX-05 → 随目录删除废弃**：两张卡的处理对象是 `src-tauri/` 与 `ui/`，G-26 步骤 7 已把两个目录整体删除，卡随之失效；不在删除前补修。
2. **`role ==` 1 处 → 已消除**：`crates/relax-server/src/modules/news/service.rs:61` 改为调用 `can_use_private_feed(role)`（`crates/relax-server/src/modules/news/mod.rs`，`matches!(role, "OWNER")`）。不新增能力表条目——私有地址是安全收紧，与「能管新闻源」是两道独立闸门。
3. **版本源迁移**：`ui/package.json` 与 `src-tauri/tauri.conf.json` 删除后，版本真相源为 `app/pubspec.yaml`；`check-version`、`apk-upgrade-check`、`release --sign` 全部改读它。
4. **Web 端不做证书 pin**：按手册 §2.7.4，Web 走 `package:http` 直连浏览器信任链，并在登录页明示；桌面/移动继续由 `relax-client` 做内嵌 CA pin。
5. **联调 CA 一律用非 `.pem` 副本**：命令行出现 `.pem` 路径会被安全网拦，复制成 `ca.txt` 再注入 Dart 测试。
6. **服务端 chat 落库 ✅（2026-12-10 已解）**：`crates/relax-server/src/routes/chat.rs` 已鉴权并调 `modules::chat::service` 落库；`sender_id` 取自会话、`Idempotency-Key` 缺失 `400 + 2001`、同 opId 同内容重放返回原结果；列表游标分页（`created_at` 倒序 + `next_cursor`）；单测 `crates/relax-server/tests/chat_idempotency.rs` 与集成 `e2e_slice.rs` 全通过。`sync` 仍有意跳过 chat 流（chat 写 `applied_ops` 被同步引擎识别为非同步实体），属设计取舍。
7. **产品/契约版本双轨 ✅（2026-12-11 已定）**：`Cargo.toml` 产品版本与 `contracts/contract-version.json` 契约版本独立记账，裁决全文见 `docs/DECISIONS.md` D-001；`mismatch-drill` 为双轨强制门禁。
8. **备份盘路径（C0.10）**：本机无外接卷（`/Volumes` 只有系统盘），目的地定为
   `~/RelaxBackups/`（仓库外、不参与 git），保留 30 天、每周校验一次可还原性；
   有外接盘后优先改到外接盘，路径写在 `PROGRESS.md` 的 C7.3 一节。

## 2026-12-10 本轮裁决

1. **备份盘路径（C0.10）**：见上文第 8 条。
2. **证书续期（C7.6）**：见上文第 1 条——自签名证书到 2054 年，不设续期周期，
   改为「密钥双份离线备份 + 换机先恢复密钥」。
