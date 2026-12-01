//! 渐进式 ci 编排：逐条打印闸门结论；遇首个 FAIL 即停；--strict 下任何 SKIP 判红。
//! 十闸门全部建成（含 fmt/clippy/test 三实跑闸门），正常路径无 SKIP。

use super::{
    check_clippy, check_docs, check_flutter, check_fmt, check_gen, check_no_skips, check_size,
    check_test, check_ui, check_version, validate, GateResult, Outcome,
};
use crate::Exit;

type Gate = (&'static str, fn() -> GateResult);

pub fn run_ci(strict: bool) -> Exit {
    println!("== relax ci {} ==", if strict { "--strict" } else { "" });

    let mut gates: Vec<Gate> = vec![
        ("validate", validate::validate_all),
        ("check-gen", check_gen),
        ("check-ui", check_ui),
        ("check-flutter", check_flutter),
        ("check-version", check_version),
        ("check-docs", check_docs),
        ("check-size", check_size),
        ("check-no-skips", check_no_skips),
    ];
    gates.extend([
        ("fmt", check_fmt as fn() -> GateResult),
        ("clippy", check_clippy),
        ("test", check_test),
    ]);

    let mut skips = 0;
    for (name, gate) in gates {
        let result = gate();
        println!("[{:>4}] {:<16} {}", result.tag(), name, result.detail);
        match result.outcome {
            Outcome::Fail => {
                println!("ci 中止于闸门 {}", name);
                return Exit::ValidationFailed;
            }
            Outcome::Skip => skips += 1,
            Outcome::Pass => {}
        }
    }

    if skips > 0 {
        println!("渐进式 ci：{} 个闸门尚未建成（记 SKIP）", skips);
        if strict {
            println!("--strict：SKIP 视为失败");
            return Exit::ValidationFailed;
        }
    }
    println!("渐进式 ci 完成");
    Exit::Ok
}
