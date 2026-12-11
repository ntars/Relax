//! 运维台「启停」面板（一.1 #4）：监听状态 + 证书状态 + 隧道模式 + 开机自启。
//! 监听器用 `std::net` 在 serve 启动时取真实绑定结果，存入进程级 `RUNTIME`；
//! 自启走平台 launchd/systemd user/注册表（Win 暂 no-op 标注）。

use serde::Serialize;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::SystemTime;

/// 进程级运行事实（serve 启动时写入；运维台 lifecycle 读）。
pub static RUNTIME: Mutex<RuntimeInfo> = Mutex::new(RuntimeInfo {
    serving: false,
    listen_addr: String::new(),
    tls: false,
    cert_path: String::new(),
    started_at: String::new(),
});

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RuntimeInfo {
    /// serve 是否在本进程内绑定成功（true = 已监听）。
    pub serving: bool,
    /// 实际监听地址（host:port）；未启动为空串。
    pub listen_addr: String,
    /// 明文 HTTP 还是 TLS 终止。
    pub tls: bool,
    /// 证书文件路径（无证书模式为空串）。
    pub cert_path: String,
    /// 进程启动时刻（RFC3339）。
    pub started_at: String,
}

impl RuntimeInfo {
    pub fn set(&mut self, serving: bool, addr: &str, tls: bool, cert: &Path) {
        let started_at = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        *self = RuntimeInfo {
            serving,
            listen_addr: addr.to_string(),
            tls,
            cert_path: cert.to_string_lossy().into_owned(),
            started_at: started_at.to_string(),
        };
    }
}

/// GET /admin/lifecycle 响应：监听/证书/隧道/自启 四状态。
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LifecycleReport {
    pub serving: bool,
    pub listen_addr: String,
    pub tls: bool,
    /// 证书文件是否存在（true = 存在）。
    pub cert_present: bool,
    /// 隧道模式（config 真源）：none / frp / tailscale。
    pub tunnel_mode: String,
    /// 开机自启是否已安装（平台检测）。
    pub autostart: bool,
    /// 平台自启能力：managed / no-op（Windows 暂不支持）。
    pub autostart_capability: &'static str,
}

/// 组装 lifecycle 报告（隧道模式从配置读）。
pub fn lifecycle_report() -> LifecycleReport {
    let rt = RUNTIME
        .lock()
        .map(|g| g.clone())
        .unwrap_or_default();
    let (cert_present, tunnel_mode) = if rt.cert_path.is_empty() {
        (false, "none".to_string())
    } else {
        let present = Path::new(&rt.cert_path).is_file();
        let tunnel = crate::modules::admin::read_config()
            .map(|c| c.tunnel_mode)
            .unwrap_or_default();
        (present, tunnel)
    };
    let (autostart, capability) = autostart_status();
    LifecycleReport {
        serving: rt.serving,
        listen_addr: rt.listen_addr,
        tls: rt.tls,
        cert_present,
        tunnel_mode,
        autostart,
        autostart_capability: capability,
    }
}

/// 平台自启检测：返回 (是否已安装, 能力标注)。
fn autostart_status() -> (bool, &'static str) {
    #[cfg(target_os = "macos")]
    {
        let home = home_dir();
        let plist = home.join("Library/LaunchAgents/cn.renhx.relaax.plist");
        (plist.is_file(), "managed")
    }
    #[cfg(target_os = "linux")]
    {
        let home = home_dir();
        let unit = home
            .join(".config/systemd/user/relax.service");
        (unit.is_file(), "managed")
    }
    #[cfg(target_os = "windows")]
    {
        (false, "no-op")
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
    {
        (false, "no-op")
    }
}

fn home_dir() -> PathBuf {
    std::env::var("HOME").map(PathBuf::from).unwrap_or_default()
}

/// 切换开机自启（仅 OWNER 可调用；Win no-op 直接成功不落地）。
pub fn set_autostart(enable: bool) -> Result<(), String> {
    let home = home_dir();
    #[cfg(target_os = "macos")]
    {
        let plist_path = home.join("Library/LaunchAgents/cn.renhx.relaax.plist");
        if enable {
            let dir = plist_path
                .parent()
                .map(|p| p.to_path_buf())
                .unwrap_or_default();
            std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
            let program = std::env::current_exe()
                .map(|p| p.to_string_lossy().into_owned())
                .unwrap_or_else(|_| "relax".to_string());
            let plist = format!(
                r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>cn.renhx.relaax</string>
  <key>ProgramArguments</key>
  <array><string>{program}</string><string>serve</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>{home}/Library/Logs/relax-serve.out</string>
  <key>StandardErrorPath</key><string>{home}/Library/Logs/relax-serve.err</string>
</dict>
</plist>
"#,
                program = program,
                home = home.display()
            );
            std::fs::write(&plist_path, plist).map_err(|e| e.to_string())?;
            // 加载（忽略失败：用户可能未登录 launchd 会话）。
            let _ = std::process::Command::new("launchctl")
                .args(["load", plist_path.to_str().unwrap_or("")])
                .output();
            Ok(())
        } else {
            let _ = std::process::Command::new("launchctl")
                .args(["unload", plist_path.to_str().unwrap_or("")])
                .output();
            let _ = std::fs::remove_file(&plist_path);
            Ok(())
        }
    }
    #[cfg(target_os = "linux")]
    {
        let unit_path = home.join(".config/systemd/user/relax.service");
        if enable {
            let dir = unit_path
                .parent()
                .map(|p| p.to_path_buf())
                .unwrap_or_default();
            std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
            let program = std::env::current_exe()
                .map(|p| p.to_string_lossy().into_owned())
                .unwrap_or_else(|_| "relax".to_string());
            let unit = format!(
                "[Unit]\nDescription=Relax 家庭服务\n\n[Service]\nExecStart={program} serve\nRestart=on-failure\n\n[Install]\nWantedBy=default.target\n"
            );
            std::fs::write(&unit_path, unit).map_err(|e| e.to_string())?;
            let _ = std::process::Command::new("systemctl")
                .args(["--user", "enable", "relax.service"])
                .output();
            Ok(())
        } else {
            let _ = std::process::Command::new("systemctl")
                .args(["--user", "disable", "relax.service"])
                .output();
            let _ = std::fs::remove_file(&unit_path);
            Ok(())
        }
    }
    #[cfg(target_os = "windows")]
    {
        // 暂 no-op：注册表 Run 键写法留后续轮（需 winapi 依赖决策）。
        let _ = enable;
        Ok(())
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
    {
        let _ = enable;
        Err("当前平台不支持开机自启".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn runtime_info_roundtrip() {
        let mut info = RuntimeInfo::default();
        info.set(
            true,
            "127.0.0.1:8443",
            true,
            Path::new("deploy/certs/server.pem"),
        );
        assert!(info.serving);
        assert_eq!(info.listen_addr, "127.0.0.1:8443");
        assert!(info.tls);
        assert!(!info.cert_path.is_empty());
    }

    #[test]
    fn lifecycle_report_shape() {
        let r = lifecycle_report();
        assert!(matches!(
            r.autostart_capability,
            "managed" | "no-op"
        ));
        assert!(!r.tunnel_mode.is_empty());
    }

    #[test]
    fn autostart_status_is_consistent() {
        let (installed, capability) = autostart_status();
        let _ = installed;
        assert!(matches!(capability, "managed" | "no-op"));
    }
}
