//! check-flutter：Flutter 层的边界门禁（手册 2.7.3 的五条）。
//! 全部是符号级静态扫描，不调 flutter / dart 工具链，所以 `--offline` 也能跑。
//! 判定思路与 check-ui 一致：业务逻辑只能在 Rust 里，UI 层一旦有网络/持久化能力，
//! 模型就会把业务写上去，最终变成两套并行实现。

use super::{root, GateResult};
use std::fs;
use std::path::{Path, PathBuf};

const LIB: &str = "app/lib";
const UI: &str = "app/lib/ui";
const STATE: &str = "app/lib/state";
const DATA: &str = "app/lib/data";
const GENERATED: &str = "app/lib/src/rust";
const TESTS: &str = "app/test";
/// 集成测试单独放：要真实服务端，不随默认 `flutter test` 跑，
/// 但同样不许出现 skip 标记，否则等于悄悄停跑。
const LIVE_TESTS: &str = "app/test_live";

/// ui/ 与 state/ 不许有的能力：网络与平台 IO。
const BANNED_RENDER_LAYER: [&str; 3] = ["dart:io", "dart:html", "package:http"];
/// 任何 lib/ 文件都不许有的前端持久化：状态落 Rust，客户端不留副本。
const BANNED_PERSISTENCE: [&str; 2] = ["shared_preferences", "sqflite"];
/// 生成物标记：codegen 输出必须被 git 标注为生成，避免被手工改。
const GENERATED_MARKER: &str = "app/lib/src/rust/** linguist-generated=true";
/// 测试不许被跳过。
const SKIP_MARKERS: [&str; 2] = ["skip:", "@Skip("];

pub fn check_flutter() -> GateResult {
    let mut problems = Vec::new();
    problems.extend(scan_banned_symbols());
    problems.extend(check_ffi_boundary());
    problems.extend(check_generated_marker());
    problems.extend(check_no_skipped_tests());

    if problems.is_empty() {
        GateResult::pass(
            "Flutter 五条边界：渲染层零网络、FFI 收口 data/、零前端持久化、生成物有标记、无跳过测试",
        )
    } else {
        GateResult::fail(format!(
            "check-flutter 命中 {} 处:\n  {}",
            problems.len(),
            problems.join("\n  ")
        ))
    }
}

/// 前两条：渲染层的网络能力 + 全 lib 的前端持久化。
fn scan_banned_symbols() -> Vec<String> {
    let mut hits = Vec::new();
    let generated = root().join(GENERATED);
    for file in dart_files(&root().join(LIB)) {
        // 生成物由 codegen 决定内容，不参与扫描（它的 IO 依赖是桥接层的固有部分）。
        if file.starts_with(&generated) {
            continue;
        }
        let rel = rel_path(&file);
        let render_layer = rel.starts_with(UI) || rel.starts_with(STATE);
        let Ok(text) = fs::read_to_string(&file) else {
            continue;
        };
        for (no, line) in code_lines(&text) {
            if render_layer {
                for symbol in BANNED_RENDER_LAYER {
                    if line.contains(symbol) {
                        hits.push(format!("{rel}:{no} 渲染层出现 {symbol}"));
                    }
                }
            }
            for symbol in BANNED_PERSISTENCE {
                if line.contains(symbol) {
                    hits.push(format!("{rel}:{no} 前端持久化 {symbol}"));
                }
            }
        }
    }
    hits
}

/// 第三条：所有 FFI 调用收口在 lib/data/，其余 lib/ 文件不许 import 生成物。
fn check_ffi_boundary() -> Vec<String> {
    let mut hits = Vec::new();
    let generated = root().join(GENERATED);
    for file in dart_files(&root().join(LIB)) {
        if file.starts_with(&generated) {
            continue;
        }
        let rel = rel_path(&file);
        if rel.starts_with(DATA) {
            continue;
        }
        let Ok(text) = fs::read_to_string(&file) else {
            continue;
        };
        for (no, line) in code_lines(&text) {
            if line.contains("src/rust") {
                hits.push(format!("{rel}:{no} 只有 lib/data/ 可以 import 生成物"));
            }
        }
    }
    hits
}

/// 第四条：生成目录存在且被 git 标注为生成，防止手改桥接层。
fn check_generated_marker() -> Vec<String> {
    let mut hits = Vec::new();
    if !root().join(GENERATED).is_dir() {
        hits.push(format!(
            "{GENERATED} 不存在：先跑 flutter_rust_bridge_codegen"
        ));
    }
    let attributes = root().join(".gitattributes");
    match fs::read_to_string(&attributes) {
        Ok(text) if text.contains(GENERATED_MARKER) => {}
        Ok(_) => hits.push(format!(".gitattributes 缺 `{GENERATED_MARKER}`")),
        Err(err) => hits.push(format!(".gitattributes 读不到：{err}")),
    }
    hits
}

/// 第五条：测试文件不许 skip（跳过的测试等于没写）。
fn check_no_skipped_tests() -> Vec<String> {
    let mut hits = Vec::new();
    let mut files = dart_files(&root().join(TESTS));
    files.extend(dart_files(&root().join(LIVE_TESTS)));
    for file in files {
        let rel = rel_path(&file);
        let Ok(text) = fs::read_to_string(&file) else {
            continue;
        };
        for (no, line) in code_lines(&text) {
            for marker in SKIP_MARKERS {
                if line.contains(marker) {
                    hits.push(format!("{rel}:{no} 测试被跳过（{marker}）"));
                }
            }
        }
    }
    hits
}

/// 收集目录下所有 .dart 文件，按路径排序保证输出稳定。
fn dart_files(dir: &Path) -> Vec<PathBuf> {
    let mut files = Vec::new();
    collect(dir, &mut files);
    files.sort();
    files
}

fn collect(dir: &Path, files: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.filter_map(|e| e.ok()) {
        let path = entry.path();
        if path.is_dir() {
            collect(&path, files);
        } else if path.extension().and_then(|e| e.to_str()) == Some("dart") {
            files.push(path);
        }
    }
}

/// 取 `//` 之前的代码部分：注释里写 `dart:io` 说明为什么禁它，不该判红。
fn code_lines(text: &str) -> impl Iterator<Item = (usize, &str)> {
    text.lines().enumerate().map(|(index, line)| {
        let code = line.split("//").next().unwrap_or("");
        (index + 1, code)
    })
}

fn rel_path(path: &Path) -> String {
    path.strip_prefix(root())
        .unwrap_or(path)
        .to_string_lossy()
        .replace('\\', "/")
}
