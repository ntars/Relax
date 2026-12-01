//! FFI 函数：全部是 `relax-core` 纯函数的薄包装（手册 2.7.5 步骤 1）。
//!
//! 边界约定：只用 i32/u32/bool/String 这类 Dart 能直接表达的类型；
//! `chrono::NaiveDate` 在边界上折算成 `YYYY-MM-DD` 字符串，不把 chrono 类型泄漏给 Dart。
//! 错误一律 `Result<_, String>`：String 里带 core 的 Display 文案，Dart 侧只做展示分支。

use chrono::NaiveDate;
use relax_core::lunar::{lunar_to_solar, solar_to_lunar};
use relax_core::rrule::{expand_rrule, occurrence_key};

/// 农历日期在 FFI 边界的扁平表示。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LunarDateOut {
    pub year: i32,
    pub month: u32,
    pub day: u32,
    pub is_leap: bool,
}

/// 公历 → 农历（`relax_core::lunar::solar_to_lunar`）。
pub fn solar_to_lunar_ffi(y: i32, m: u32, d: u32) -> Result<LunarDateOut, String> {
    solar_to_lunar(y, m, d)
        .map(|x| LunarDateOut {
            year: x.year,
            month: x.month,
            day: x.day,
            is_leap: x.is_leap,
        })
        .map_err(|e| e.to_string())
}

/// 农历 → 公历，返回 `YYYY-MM-DD`（`relax_core::lunar::lunar_to_solar`）。
pub fn lunar_to_solar_ffi(y: i32, m: u32, d: u32, leap: bool) -> Result<String, String> {
    lunar_to_solar(y, m, d, leap)
        .map(|x| x.format("%Y-%m-%d").to_string())
        .map_err(|e| e.to_string())
}

/// RRULE 解析 + 展开（`relax_core::rrule::expand_rrule`），日期同样是 `YYYY-MM-DD`。
pub fn expand_rrule_ffi(
    rule: String,
    from: String,
    to: String,
    cap: u32,
) -> Result<Vec<String>, String> {
    let from = parse_date(&from)?;
    let to = parse_date(&to)?;
    expand_rrule(&rule, from, to, cap)
        .map(|days| {
            days.iter()
                .map(|d| d.format("%Y-%m-%d").to_string())
                .collect()
        })
        .map_err(|e| e.to_string())
}

/// 通知去重键（`relax_core::rrule::occurrence_key`）。
pub fn occurrence_key_ffi(schedule_id: String, occ_at: String, member_id: String) -> String {
    occurrence_key(&schedule_id, &occ_at, &member_id)
}

fn parse_date(s: &str) -> Result<NaiveDate, String> {
    NaiveDate::parse_from_str(s, "%Y-%m-%d").map_err(|e| format!("无效日期 {s}: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 判据（手册 2.7.5 步骤 1）：FFI 结果必须与 core 单测一致，故此处与 core 同值断言。
    #[test]
    fn solar_to_lunar_matches_core() {
        let out = solar_to_lunar_ffi(2024, 2, 10).expect("2024-02-10 应可转换");
        let core = solar_to_lunar(2024, 2, 10).expect("core 同值");
        assert_eq!(out.year, core.year);
        assert_eq!(out.month, core.month);
        assert_eq!(out.day, core.day);
        assert_eq!(out.is_leap, core.is_leap);
    }

    #[test]
    fn lunar_solar_roundtrip() {
        for (y, m, d) in [(2024, 2, 10), (2026, 1, 1), (1999, 12, 31)] {
            let lunar = solar_to_lunar_ffi(y, m, d).expect("转换成功");
            let back = lunar_to_solar_ffi(lunar.year, lunar.month, lunar.day, lunar.is_leap)
                .expect("回转成功");
            let want = format!("{y:04}-{m:02}-{d:02}");
            assert_eq!(back, want, "公历 {want} 往返不一致");
        }
    }

    #[test]
    fn rrule_expand_matches_core() {
        let ffi = expand_rrule_ffi(
            "FREQ=DAILY;COUNT=3".to_string(),
            "2026-01-01".to_string(),
            "2026-01-31".to_string(),
            100,
        )
        .expect("展开成功");
        assert_eq!(ffi, vec!["2026-01-01", "2026-01-02", "2026-01-03"]);

        let core = expand_rrule(
            "FREQ=DAILY;COUNT=3",
            NaiveDate::from_ymd_opt(2026, 1, 1).expect("合法日期"),
            NaiveDate::from_ymd_opt(2026, 1, 31).expect("合法日期"),
            100,
        )
        .expect("core 展开成功");
        let core_str: Vec<String> = core
            .iter()
            .map(|d| d.format("%Y-%m-%d").to_string())
            .collect();
        assert_eq!(ffi, core_str);
    }

    #[test]
    fn invalid_input_maps_to_message() {
        let err = expand_rrule_ffi(
            "FREQ=HOURLY".to_string(),
            "2026-01-01".to_string(),
            "2026-01-02".to_string(),
            10,
        )
        .expect_err("HOURLY 不在子集内");
        assert!(err.contains("无效的 RRule"), "实际错误文案: {err}");

        let bad = expand_rrule_ffi(
            "FREQ=DAILY".to_string(),
            "2026-13-01".to_string(),
            "2026-01-02".to_string(),
            10,
        )
        .expect_err("非法日期必须报错");
        assert!(bad.contains("无效日期"), "实际错误文案: {bad}");
    }

    #[test]
    fn occurrence_key_is_stable() {
        assert_eq!(
            occurrence_key_ffi(
                "s1".to_string(),
                "2026-01-01T08:00:00Z".to_string(),
                "m1".to_string()
            ),
            "s1|2026-01-01T08:00:00Z|m1"
        );
    }
}
