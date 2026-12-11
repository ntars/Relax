//! 运维台「资源占用」面板（一.1 #2）：进程 RSS + DB 大小 + 磁盘余量 + 备份盘占用。
//! 口径与性能节一致（`/usr/bin/time -l` 的 MAXRSS 同源：进程常驻集）。
//! CPU 需双采样窗口，首版不做（面板显示 —）。

use serde::Serialize;
use std::fs;
use std::path::Path;

/// GET /admin/usage 响应（全字段单位显式：MB / 字节）。
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UsageReport {
    /// 进程 RSS（MB）；取不到为 0。
    pub rss_mb: u64,
    /// 主库文件大小（字节）；文件不存在为 0。
    pub db_bytes: u64,
    /// 数据目录所在卷的可用空间（字节）。
    pub disk_free_bytes: u64,
    /// 备份目录递归占用（字节）；目录不存在为 0。
    pub backup_used_bytes: u64,
}

/// 组装 usage 报告：路径解析与 service 同口径（RELAX_* 可覆盖）。
pub fn usage(db_path: &Path, data_dir: &Path, backup_dir: &Path) -> UsageReport {
    UsageReport {
        rss_mb: current_rss_mb(),
        db_bytes: file_size(db_path),
        disk_free_bytes: free_space(data_dir),
        backup_used_bytes: dir_size(backup_dir),
    }
}

/// 当前进程 RSS（MiB）：macOS 走 mach task_info，Linux 走 /proc/self/statm，其余 0。
pub fn current_rss_mb() -> u64 {
    #[cfg(target_os = "macos")]
    {
        let mut info: libc::mach_task_basic_info = unsafe { std::mem::zeroed() };
        let mut count = libc::MACH_TASK_BASIC_INFO_COUNT;
        let k = unsafe {
            // libc 的 mach_task_self 已标 deprecated；此值在 mach 语义下恒为 0。
            #[allow(deprecated)]
            let task = libc::mach_task_self();
            libc::task_info(
                task,
                libc::MACH_TASK_BASIC_INFO,
                &mut info as *mut _ as *mut _,
                &mut count,
            )
        };
        if k == 0 {
            (info.resident_size as u64 / (1024 * 1024)) as u64
        } else {
            0
        }
    }
    #[cfg(target_os = "linux")]
    {
        if let Ok(text) = fs::read_to_string("/proc/self/statm") {
            let fields: Vec<&str> = text.split_whitespace().collect();
            if fields.len() >= 2 {
                // page 1 → 4096 字节；statm 的 resident 是第 2 列。
                fields[1].parse::<u64>().unwrap_or(0) * 4096 / (1024 * 1024)
            } else {
                0
            }
        } else {
            0
        }
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux")))]
    {
        0
    }
}

fn file_size(path: &Path) -> u64 {
    fs::metadata(path).map(|m| m.len()).unwrap_or(0)
}

/// 卷可用空间（字节）：`statvfs` 取 data_dir 所在卷。
pub fn free_space(dir: &Path) -> u64 {
    let path = dir.to_string_lossy().into_owned();
    let cstr = std::ffi::CString::new(path).unwrap_or_default();
    if cstr.is_empty() {
        return 0;
    }
    let mut buf: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(cstr.as_ptr(), &mut buf) } == 0 {
        buf.f_bavail as u64 * buf.f_frsize as u64
    } else {
        0
    }
}

/// 目录递归求和（字节）；目录不存在为 0。
pub fn dir_size(dir: &Path) -> u64 {
    let mut stack = vec![dir.to_path_buf()];
    let mut total = 0u64;
    while let Some(p) = stack.pop() {
        let entries = match fs::read_dir(&p) {
            Ok(e) => e,
            Err(_) => continue,
        };
        for entry in entries.flatten() {
            let ft = entry.file_type().ok();
            match ft {
                Some(t) if t.is_file() => total += entry.metadata().map(|m| m.len()).unwrap_or(0),
                Some(t) if t.is_dir() => stack.push(entry.path()),
                _ => {}
            }
        }
    }
    total
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rss_is_nonzero_when_process_is_running() {
        // 测试进程自身必有 RSS；只断言 > 0，不设精确值（跨平台差异）。
        assert!(current_rss_mb() > 0);
    }

    #[test]
    fn free_space_positive_for_existing_dir() {
        let dir = std::env::temp_dir();
        assert!(free_space(&dir) > 0);
    }

    #[test]
    fn dir_size_sums_nested_files() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        fs::create_dir_all(root.join("a/b")).unwrap();
        fs::write(root.join("x.bin"), vec![0u8; 100]).unwrap();
        fs::write(root.join("a/b/y.bin"), vec![0u8; 50]).unwrap();
        assert_eq!(dir_size(root), 150);
        assert_eq!(dir_size(&root.join("a")), 50);
        assert_eq!(dir_size(&root.join("nope")), 0);
    }

    #[test]
    fn usage_report_defaults_on_missing_paths() {
        let tmp = tempfile::tempdir().unwrap();
        let r = usage(
            &tmp.path().join("no.db"),
            tmp.path(),
            &tmp.path().join("no-backup"),
        );
        assert_eq!(r.db_bytes, 0);
        assert_eq!(r.backup_used_bytes, 0);
        assert!(r.disk_free_bytes > 0);
    }
}
