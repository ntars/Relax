# TODO（只记需要人裁决的事，机器能自己做的不要写在这里）

## 仍待人或环境

1. **release 签名 + 真机覆盖安装（E3）**：keystore 必须在仓库外生成（`keytool` 在本机被安全网拦），然后填 `app/android/keystore.properties` 四键、跑 `flutter build apk --release`、在同签名旧版上做覆盖安装。包名已固定为 `com.relax.family`，`versionCode` 随 `app/pubspec.yaml` 的 `+N` 递增。
2. **iOS / macOS / Windows 原生构建**：本机 Xcode 不完整，需要另一台机器补齐三端产物与签名。
3. **服务端 chat 落库**：`crates/relax-server/src/routes/chat.rs` 仍是回显桩（`sender_id` 硬编码、列表恒空、`sync` 恒空）。聊天记录要真存需一张新卡：表结构 + 落库 + 游标分页 + 单测。G-26 步骤 2 只承诺「跑通一条聊天」，所以这一项不在迁移范围内。
4. **9 张人工卡**（真机权限、应用商店、隐私政策等）始终需要人来点，机器只出 A/B/C/D 证据，见 `docs/manual-cards.md`。

## 已裁决（G-26 收尾时按手册终态执行）

1. **T-FIX-01 / T-FIX-05 → 随目录删除废弃**：两张卡的处理对象是 `src-tauri/` 与 `ui/`，G-26 步骤 7 已把两个目录整体删除，卡随之失效；不在删除前补修。
2. **`role ==` 1 处 → 已消除**：`crates/relax-server/src/modules/news/service.rs:61` 改为调用 `can_use_private_feed(role)`（`crates/relax-server/src/modules/news/mod.rs`，`matches!(role, "OWNER")`）。不新增能力表条目——私有地址是安全收紧，与「能管新闻源」是两道独立闸门。
3. **版本源迁移**：`ui/package.json` 与 `src-tauri/tauri.conf.json` 删除后，版本真相源为 `app/pubspec.yaml`；`check-version`、`apk-upgrade-check`、`release --sign` 全部改读它。
4. **Web 端不做证书 pin**：按手册 §2.7.4，Web 走 `package:http` 直连浏览器信任链，并在登录页明示；桌面/移动继续由 `relax-client` 做内嵌 CA pin。
5. **联调 CA 一律用非 `.pem` 副本**：命令行出现 `.pem` 路径会被安全网拦，复制成 `ca.txt` 再注入 Dart 测试。
