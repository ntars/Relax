# 回滚包索引（version 0.1.0）

> 由 `cargo xtask release --sign` 生成。回滚原则见手册 13.5：schema 只前不后，上一版必须能读新 schema；
> Android 不允许装更低 versionCode，故回滚包必须用**更高** versionCode 重打同一份代码。

## 服务端（可直接回滚）

- `../server-0.1.0.tar.gz`：与当前发布同代码。解压覆盖 → 先 `relax migrate` → `relax serve`。
- 强制重启：`launchctl kickstart -k gui/$(id -u)/dev.relax.server`。

## 客户端（pending，需真机签名）

- 回滚 APK：`versionCode=2`（当前 1 +1），同一份代码重打。
- 状态：**未构建**——需 keystore 与 Android NDK 真机签名，属 E3，禁止伪造。
- 签字位：构建人 _____ 日期 _____ sha256 _____

## 数据

- 用对应备份 manifest 恢复到临时目录，`restore --verify-only` 通过再切流量；不在生产目录原地恢复。
