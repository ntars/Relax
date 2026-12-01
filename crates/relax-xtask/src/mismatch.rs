//! 契约升版演练（手册 C7.7 / 6.6 第 10 条）：旧 APK 遇新服务端 + 双版本并存。
//! 构造 mismatch 场景，断言契约兼容判定与 3003 CONTRACT_MISMATCH 返回路径正确。
//! 纯静态演练（真机部分属 E3 人工卡 C7.6 之外，见附录 C），不依赖 semver crate。

use crate::gates::GateResult;
use serde_json::Value;
use std::fs;
use std::path::PathBuf;

type SemVer = (u64, u64, u64);

fn root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..")
}

/// 语义化版本三段解析（major.minor.patch），不依赖 semver crate。
/// 拒绝非三段、空段、非数字段，避免字典序比较在 1.9 vs 1.10 上出错。
fn parse_version(s: &str) -> Option<SemVer> {
    let parts: Vec<&str> = s.split('.').collect();
    if parts.len() != 3 {
        return None;
    }
    let mut out = [0u64; 3];
    for (i, part) in parts.iter().enumerate() {
        if part.is_empty() || !part.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        out[i] = part.parse().ok()?;
    }
    Some((out[0], out[1], out[2]))
}

fn in_range(ver: SemVer, min: SemVer, max: SemVer) -> bool {
    ver >= min && ver <= max
}

fn load_json(name: &str) -> Option<Value> {
    fs::read_to_string(root().join("contracts").join(name))
        .ok()?
        .parse()
        .ok()
}

fn contract_range() -> Option<(SemVer, SemVer)> {
    let v = load_json("contract-version.json")?;
    let min = parse_version(v.get("minSupportedVersion")?.as_str()?)?;
    let max = parse_version(v.get("maxSupportedVersion")?.as_str()?)?;
    Some((min, max))
}

/// 校验 3003 CONTRACT_MISMATCH 在契约与前端均可投递（E3003 全屏提示路径）。
fn check_3003_path() -> Result<String, String> {
    let errors = load_json("error-codes.json")
        .and_then(|v| v.get("errors").and_then(|e| e.as_array()).cloned())
        .ok_or_else(|| "error-codes.json 不可读".to_string())?;
    let m = errors
        .iter()
        .find(|i| i.get("code").and_then(|c| c.as_u64()) == Some(3003))
        .ok_or_else(|| "错误码缺 3003 CONTRACT_MISMATCH".to_string())?;
    if m.get("name").and_then(|n| n.as_str()) != Some("CONTRACT_MISMATCH") {
        return Err("3003 名称不是 CONTRACT_MISMATCH".into());
    }
    if m.get("http").and_then(|h| h.as_u64()) != Some(426) {
        return Err("3003 HTTP 不是 426".into());
    }
    // G-26 之后前端是 Dart：ui/ 已删除时改查 Dart 侧的两个落点。
    let gen_path = root().join("ui/src/gen/error-codes.ts");
    if gen_path.exists() {
        let gen = fs::read_to_string(&gen_path).unwrap_or_default();
        if !gen.contains("3003:") {
            return Err("前端生成物缺 3003 映射".into());
        }
        let status = fs::read_to_string(root().join("ui/src/state/status.ts")).unwrap_or_default();
        if !status.contains("3003") {
            return Err("前端状态层缺 3003 处理".into());
        }
    } else {
        let chat = fs::read_to_string(root().join("app/lib/state/chat_state.dart"))
            .map_err(|e| format!("读取 chat_state.dart 失败: {e}"))?;
        if !chat.contains("3003") {
            return Err("Flutter 聊天状态层缺 3003 处理".into());
        }
        let status = fs::read_to_string(root().join("app/lib/state/settings_state.dart"))
            .map_err(|e| format!("读取 settings_state.dart 失败: {e}"))?;
        if !status.contains("3003") {
            return Err("Flutter 状态屏缺 3003 处理".into());
        }
    }
    Ok("3003 CONTRACT_MISMATCH 契约+前端可投递".into())
}

pub fn run_mismatch_drill() -> GateResult {
    let Some((min, max)) = contract_range() else {
        return GateResult::fail("contract-version.json 兼容范围不可解析");
    };

    // 场景 1：旧 APK（契约低）遇新服务端 → 不在范围 → 3003 停业务。
    let old_apk = parse_version("0.9.0").unwrap();
    // 场景 2：双版本并存——当前版 1.0.0 与同 MINOR 内的 1.1.0 同服可连。
    let current = contract_range()
        .and_then(|_| load_json("contract-version.json"))
        .and_then(|v| {
            v.get("version")
                .and_then(|s| s.as_str())
                .map(str::to_string)
        })
        .and_then(|s| parse_version(&s))
        .unwrap_or((1, 0, 0));
    let next_minor = (current.0, current.1 + 1, 0);
    // 场景 3：契约回退/越界——major 跳跃 2.0.0 与上限外 1.256.0 → 3003。
    let major_jump = (max.0 + 1, 0, 0);
    let above_max = (max.0, max.1, max.2 + 1);
    // 边界：max 本身兼容。
    let at_max = max;

    let scenarios: [(&str, bool, &str); 6] = [
        (
            "旧 APK 0.9.0 遇新服务端",
            !in_range(old_apk, min, max),
            "判不兼容→客户端 3003 停业务",
        ),
        (
            "双版本并存 当前版可连",
            in_range(current, min, max),
            "当前契约版在兼容范围",
        ),
        (
            "双版本并存 下一 MINOR 可连",
            in_range(next_minor, min, max),
            "1.x 内新旧 APK 并存",
        ),
        (
            "major 跳跃 2.0.0 拒绝",
            !in_range(major_jump, min, max),
            "越界→3003，契约不降级",
        ),
        (
            "上限外 1.256.0 拒绝",
            !in_range(above_max, min, max),
            "超 maxSupportedVersion→3003",
        ),
        (
            "上限边界 max 可连",
            in_range(at_max, min, max),
            "max 闭区间兼容",
        ),
    ];

    let mut failures = Vec::new();
    for (name, ok, hint) in &scenarios {
        if !*ok {
            failures.push(format!("{}（{}）", name, hint));
        }
    }
    let path_detail = match check_3003_path() {
        Ok(detail) => detail,
        Err(e) => {
            failures.push(e);
            String::new()
        }
    };

    if failures.is_empty() {
        GateResult::pass(format!(
            "契约升版演练 6 场景 PASS；{}；范围 {:?}~{:?}",
            path_detail, min, max
        ))
    } else {
        GateResult::fail(format!(
            "契约升版演练失败 {} 项: {}",
            failures.len(),
            failures.join("; ")
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_version_rejects_malformed() {
        assert_eq!(parse_version("1.2.3"), Some((1, 2, 3)));
        assert_eq!(parse_version("1.2"), None);
        assert_eq!(parse_version("1.2.x"), None);
        assert_eq!(parse_version("1..3"), None);
        assert_eq!(parse_version("01.002.0003"), Some((1, 2, 3)));
    }

    #[test]
    fn numeric_compare_not_lexicographic() {
        // 字典序会把 1.10.0 误判为小于 1.9.0；数值比较必须正确。
        assert!(parse_version("1.10.0").unwrap() > parse_version("1.9.0").unwrap());
        let (min, max) = contract_range().expect("真实契约范围可解析");
        assert!(in_range(parse_version("1.10.0").unwrap(), min, max));
        assert!(!in_range(parse_version("0.9.0").unwrap(), min, max));
    }

    #[test]
    fn drill_passes_on_real_workspace() {
        let r = run_mismatch_drill();
        assert_eq!(r.outcome, crate::gates::Outcome::Pass, "{}", r.detail);
    }

    #[test]
    fn out_of_range_is_rejected() {
        let (min, max) = contract_range().unwrap();
        assert!(!in_range((max.0 + 1, 0, 0), min, max));
        assert!(!in_range((min.0, min.1.wrapping_sub(1), 0), min, max));
    }
}
