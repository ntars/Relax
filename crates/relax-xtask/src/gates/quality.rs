//! CI 三闸门（手册 8.2 / 8.6）：在真 workspace 上跑 fmt / clippy / test，
//! 用命令退出码作结论，不再记 SKIP。全部 `--offline` 保证可复现（与 security/perf 一致）。

use super::{root, GateResult};
use std::process::Command;

/// 统一执行 cargo 子命令，返回 (退出成功?, 完整合并输出)。
fn run_cargo(args: &[&str]) -> (bool, String) {
    let output = Command::new("cargo")
        .args(args)
        .current_dir(root())
        .output();
    let output = match output {
        Ok(o) => o,
        Err(e) => return (false, format!("启动 cargo 失败: {e}")),
    };
    let mut text = String::from_utf8_lossy(&output.stdout).into_owned();
    text.push_str(&String::from_utf8_lossy(&output.stderr));
    (output.status.success(), text)
}

/// 取最后若干关键行作为 detail，避免把整段日志塞进 ci 输出。
fn summarize(text: &str) -> String {
    let lines: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
    let start = lines.len().saturating_sub(4);
    lines[start..].join(" | ")
}

/// 从 cargo test 完整输出累加所有 `test result: ok. N passed` 的 N。
fn count_passed(text: &str) -> usize {
    text.lines()
        .filter(|l| l.contains("test result: ok."))
        .filter_map(|l| l.split("test result: ok.").nth(1))
        .filter_map(|rest| rest.split_whitespace().next())
        .filter_map(|n| n.parse::<usize>().ok())
        .sum()
}

pub fn check_fmt() -> GateResult {
    let (ok, text) = run_cargo(&["fmt", "--all", "--check"]);
    if ok {
        GateResult::pass("cargo fmt --all --check：全 workspace 无 diff")
    } else {
        GateResult::fail(format!(
            "cargo fmt --all --check 失败：{}",
            summarize(&text)
        ))
    }
}

pub fn check_clippy() -> GateResult {
    let (ok, text) = run_cargo(&[
        "clippy",
        "--workspace",
        "--all-targets",
        "--offline",
        "--",
        "-D",
        "warnings",
    ]);
    if ok {
        GateResult::pass("cargo clippy --workspace --all-targets -- -D warnings：0 error")
    } else {
        GateResult::fail(format!(
            "cargo clippy -D warnings 失败：{}",
            summarize(&text)
        ))
    }
}

pub fn check_test() -> GateResult {
    let (ok, text) = run_cargo(&["test", "--workspace", "--offline"]);
    if ok {
        GateResult::pass(format!(
            "cargo test --workspace：{} 个测试通过",
            count_passed(&text)
        ))
    } else {
        // 只截尾部 4 行看不出 panic 详情，失败时把完整日志落盘，方便下一次直接翻。
        let log = std::env::temp_dir().join("relax-ci-test.log");
        let _ = std::fs::write(&log, &text);
        GateResult::fail(format!(
            "cargo test --workspace 失败：{}（完整日志 {}）",
            summarize(&text),
            log.display()
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn summarize_keeps_tail() {
        assert_eq!(summarize("a\nb\nc\nd\ne\nf"), "c | d | e | f");
    }

    #[test]
    fn summarize_handles_empty() {
        assert_eq!(summarize(""), "");
    }

    #[test]
    fn count_passed_sums_all_bins() {
        let text = "test result: ok. 12 passed; 0 failed\n\
                    test result: ok. 331 passed; 0 failed\n\
                    test result: FAILED. 1 passed";
        assert_eq!(count_passed(text), 343);
    }
}
