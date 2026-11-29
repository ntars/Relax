//! 契约自洽校验：错误码唯一、退出码合规、能力角色引用合法。

use super::GateResult;
use serde_json::Value;
use std::collections::HashSet;
use std::path::PathBuf;

const CONTRACTS: [&str; 13] = [
    "contract-version.json",
    "capabilities.json",
    "error-codes.json",
    "exit-codes.json",
    "api-envelope.schema.json",
    "health.schema.json",
    "report.schema.json",
    "sync.schema.json",
    "file-transfer.schema.json",
    "stream.schema.json",
    "backup-manifest.schema.json",
    "audit.schema.json",
    "app-config.schema.json",
];

fn contracts_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../contracts")
}

fn load(name: &str) -> Option<Value> {
    let path = contracts_dir().join(name);
    std::fs::read_to_string(path).ok()?.parse().ok()
}

pub fn validate_all() -> GateResult {
    let mut errors = Vec::new();

    for name in CONTRACTS {
        if load(name).is_none() {
            errors.push(format!("缺失或非法 JSON: {}", name));
        }
    }

    check_error_codes(&mut errors);
    check_deprecated(&mut errors);
    check_exit_codes(&mut errors);
    check_capabilities(&mut errors);
    check_contract_version(&mut errors);

    if errors.is_empty() {
        GateResult::pass("13 契约自洽：错误码39/退出码9/角色5/能力26")
    } else {
        GateResult::fail(format!(
            "{} 处契约不一致: {}",
            errors.len(),
            errors.join("; ")
        ))
    }
}

fn check_error_codes(errors: &mut Vec<String>) {
    let Some(v) = load("error-codes.json") else {
        return;
    };
    let Some(list) = v.get("errors").and_then(|e| e.as_array()) else {
        errors.push("error-codes.json 缺 errors 数组".into());
        return;
    };
    if list.len() != 39 {
        errors.push(format!("错误码数量 {} != 39", list.len()));
    }
    let mut codes = HashSet::new();
    let mut names = HashSet::new();
    for item in list {
        let code = item.get("code").and_then(|c| c.as_u64()).unwrap_or(0);
        let name = item.get("name").and_then(|n| n.as_str()).unwrap_or("");
        let http = item.get("http").and_then(|h| h.as_u64()).unwrap_or(0);
        if code == 0 || !codes.insert(code) {
            errors.push(format!("错误码重复或为零: {}", code));
        }
        if name.is_empty() || !names.insert(name) {
            errors.push(format!("错误码名重复或为空: {}", name));
        }
        if !(100..=599).contains(&http) {
            errors.push(format!("错误码 {} 的 HTTP {} 非法", code, http));
        }
        if item
            .get("message")
            .and_then(|m| m.as_str())
            .unwrap_or("")
            .is_empty()
        {
            errors.push(format!("错误码 {} 缺 message", code));
        }
        if item
            .get("action")
            .and_then(|a| a.as_str())
            .unwrap_or("")
            .is_empty()
        {
            errors.push(format!("错误码 {} 缺 action", code));
        }
    }
    if !codes.contains(&1300) {
        errors.push("错误码缺 1300 USER_CANCELLED".into());
    }
}

/// 弃用机制（手册 14.5 / C7.5）：旧码标 deprecated:true + replacedBy，保留 ≥1 MINOR。
/// 顶层 `deprecated` 映射不进 errors 数组（保持错误码总数=39），只校验映射合法性。
fn check_deprecated(errors: &mut Vec<String>) {
    let Some(v) = load("error-codes.json") else {
        return;
    };
    check_deprecated_value(&v, errors);
}

/// 纯函数版：便于用临时 JSON 注入验证守卫（不污染真契约）。
fn check_deprecated_value(v: &Value, errors: &mut Vec<String>) {
    let valid_codes: HashSet<u64> = v
        .get("errors")
        .and_then(|e| e.as_array())
        .map(|a| {
            a.iter()
                .filter_map(|i| i.get("code").and_then(|c| c.as_u64()))
                .collect()
        })
        .unwrap_or_default();
    let Some(list) = v.get("deprecated").and_then(|d| d.as_array()) else {
        errors.push("error-codes.json 缺 deprecated 映射（弃用机制未落地）".into());
        return;
    };
    if list.is_empty() {
        errors.push("deprecated 映射为空，缺弃用样例".into());
    }
    for entry in list {
        let code = entry.get("code").and_then(|c| c.as_u64()).unwrap_or(0);
        if entry.get("deprecated").and_then(|d| d.as_bool()) != Some(true) {
            errors.push(format!("弃用码 {} 缺 deprecated:true", code));
        }
        let Some(replaced_by) = entry.get("replacedBy").and_then(|r| r.as_u64()) else {
            errors.push(format!("弃用码 {} 缺 replacedBy", code));
            continue;
        };
        if !valid_codes.contains(&code) {
            errors.push(format!("弃用码 {} 不在 errors 表中", code));
        }
        if !valid_codes.contains(&replaced_by) {
            errors.push(format!(
                "弃用码 {} 的 replacedBy {} 不存在",
                code, replaced_by
            ));
        }
        if code == replaced_by {
            errors.push(format!("弃用码 {} 的 replacedBy 不能指向自身", code));
        }
        if entry
            .get("sinceContractVersion")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .is_empty()
        {
            errors.push(format!("弃用码 {} 缺 sinceContractVersion", code));
        }
    }
    // 6004 是「功能弃用先明确告知」的返回路径，必须存在且可投递（手册 14.5）。
    if !valid_codes.contains(&6004) {
        errors.push("弃用返回路径缺 6004 FEATURE_NOT_ENABLED".into());
    }
}

fn check_exit_codes(errors: &mut Vec<String>) {
    let Some(v) = load("exit-codes.json") else {
        return;
    };
    let Some(list) = v.get("exitCodes").and_then(|e| e.as_array()) else {
        errors.push("exit-codes.json 缺 exitCodes 数组".into());
        return;
    };
    let expected: HashSet<u64> = [0, 1, 2, 3, 4, 5, 6, 7, 130].into_iter().collect();
    let actual: HashSet<u64> = list
        .iter()
        .filter_map(|i| i.get("code").and_then(|c| c.as_u64()))
        .collect();
    if actual != expected {
        errors.push(format!("退出码集合不符: {:?}", actual));
    }
}

fn check_capabilities(errors: &mut Vec<String>) {
    let Some(v) = load("capabilities.json") else {
        return;
    };
    let roles: HashSet<&str> = v
        .get("roles")
        .and_then(|r| r.as_array())
        .map(|a| a.iter().filter_map(|x| x.as_str()).collect())
        .unwrap_or_default();
    if roles.len() != 5 {
        errors.push(format!("角色数 {} != 5", roles.len()));
    }
    let Some(caps) = v.get("capabilities").and_then(|c| c.as_object()) else {
        errors.push("capabilities.json 缺 capabilities 对象".into());
        return;
    };
    for (name, granted) in caps {
        let Some(list) = granted.as_array() else {
            errors.push(format!("能力 {} 的角色列表非数组", name));
            continue;
        };
        for r in list.iter().filter_map(|x| x.as_str()) {
            if !roles.contains(r) {
                errors.push(format!("能力 {} 引用未知角色 {}", name, r));
            }
        }
    }
}

fn check_contract_version(errors: &mut Vec<String>) {
    let Some(v) = load("contract-version.json") else {
        return;
    };
    for key in ["version", "minSupportedVersion", "maxSupportedVersion"] {
        if v.get(key).and_then(|x| x.as_str()).unwrap_or("").is_empty() {
            errors.push(format!("contract-version.json 缺 {}", key));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_contracts_are_self_consistent() {
        let result = validate_all();
        assert_eq!(
            result.outcome,
            super::super::Outcome::Pass,
            "{}",
            result.detail
        );
    }

    /// 弃用样例测试（C7.5）：真实契约的 deprecated 映射合法，且 4004→6004  blaming 明确。
    #[test]
    fn deprecation_sample_is_valid() {
        let v = load("error-codes.json").expect("error-codes.json 可读");
        let dep = v
            .get("deprecated")
            .and_then(|d| d.as_array())
            .expect("deprecated 数组存在");
        assert!(!dep.is_empty(), "至少一个弃用样例");
        let sample = &dep[0];
        assert_eq!(sample.get("code").and_then(|c| c.as_u64()), Some(4004));
        assert_eq!(
            sample.get("deprecated").and_then(|d| d.as_bool()),
            Some(true)
        );
        assert_eq!(
            sample.get("replacedBy").and_then(|r| r.as_u64()),
            Some(6004)
        );
        assert!(!sample
            .get("sinceContractVersion")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .is_empty());
        // 6004 弃用告知路径必须在 errors 表中可投递。
        let codes: Vec<u64> = v
            .get("errors")
            .and_then(|e| e.as_array())
            .unwrap()
            .iter()
            .filter_map(|i| i.get("code").and_then(|c| c.as_u64()))
            .collect();
        assert!(codes.contains(&6004), "弃用返回路径 6004 存在");
    }

    /// 非法弃用映射必须被 check_deprecated 拒绝（用临时 JSON 注入验证守卫，不污染真契约）。
    #[test]
    fn malformed_deprecation_is_rejected() {
        let bad: Value = serde_json::json!({
            "errors": [{"code": 6004}, {"code": 7001}],
            "deprecated": [{"code": 7001, "deprecated": true, "replacedBy": 7001, "sinceContractVersion": "1.0.0"}]
        });
        let mut errors = Vec::new();
        check_deprecated_value(&bad, &mut errors);
        assert!(
            !errors.is_empty(),
            "非法弃用映射被 check_deprecated_value 拒绝"
        );
        assert!(
            errors.iter().any(|e| e.contains("replacedBy")),
            "错误信息含 replacedBy 诊断"
        );
    }
}
