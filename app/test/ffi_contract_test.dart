// 手册 2.7.5 步骤 1 的验收测试：Dart 侧调 relax-ffi，结果必须与 Rust 单测一致。
// 断言值直接取自 relax-core 的 lunar/rrule 单测（crates/relax-core/src/lunar.rs、
// crates/relax-core/src/rrule.rs），不做"看起来合理"的猜测。
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/src/rust/api.dart';
import 'package:relax_app/src/rust/frb_generated.dart';

/// 动态库由 `cargo build -p relax-ffi` 产出在 workspace 根 target 下。
/// 从 app/ 出发需回退一层；按平台挑扩展名。
String _libraryPath() {
    final root = Directory.current.parent.path;
    if (Platform.isMacOS) {
        return '$root/target/debug/librelax_ffi.dylib';
    }
    if (Platform.isWindows) {
        return '$root/target/debug/relax_ffi.dll';
    }
    return '$root/target/debug/librelax_ffi.so';
}

void main() {
    setUpAll(() async {
        await RustLib.init(
            externalLibrary: ExternalLibrary.open(_libraryPath()),
        );
    });

    test('公历 2024-02-10 = 农历甲辰年正月初一（与 core 单测同值）', () async {
        final lunar = await solarToLunarFfi(y: 2024, m: 2, d: 10);
        expect(lunar.year, 2024);
        expect(lunar.month, 1);
        expect(lunar.day, 1);
        expect(lunar.isLeap, isFalse);
    });

    test('公历 2023-03-22 = 闰二月初一（闰月标记跨 FFI 不失真）', () async {
        final lunar = await solarToLunarFfi(y: 2023, m: 3, d: 22);
        expect(lunar.year, 2023);
        expect(lunar.month, 2);
        expect(lunar.day, 1);
        expect(lunar.isLeap, isTrue);
    });

    test('公历→农历→公历往返一致', () async {
        for (final solar in ['2024-02-10', '2023-01-22', '2025-01-29', '2000-02-05']) {
            final parts = solar.split('-').map(int.parse).toList();
            final lunar = await solarToLunarFfi(y: parts[0], m: parts[1], d: parts[2]);
            final back = await lunarToSolarFfi(
                y: lunar.year,
                m: lunar.month,
                d: lunar.day,
                leap: lunar.isLeap,
            );
            expect(back, solar, reason: '往返 $solar');
        }
    });

    test('RRULE 展开与 core 同值', () async {
        final days = await expandRruleFfi(
            rule: 'FREQ=DAILY;COUNT=3',
            from: '2026-01-01',
            to: '2026-01-31',
            cap: 100,
        );
        expect(days, ['2026-01-01', '2026-01-02', '2026-01-03']);
    });

    test('非法 RRULE 与非法日期都以错误文案返回（Dart 侧可捕获）', () async {
        await expectLater(
            expandRruleFfi(
                rule: 'FREQ=HOURLY',
                from: '2026-01-01',
                to: '2026-01-02',
                cap: 10,
            ),
            throwsA(isA<String>().having((e) => e, 'message', contains('无效的 RRule'))),
        );
        await expectLater(
            expandRruleFfi(
                rule: 'FREQ=DAILY',
                from: '2026-13-01',
                to: '2026-01-02',
                cap: 10,
            ),
            throwsA(isA<String>().having((e) => e, 'message', contains('无效日期'))),
        );
    });

    test('occurrence_key 去重键格式稳定', () async {
        final key = await occurrenceKeyFfi(
            scheduleId: 's1',
            occAt: '2026-01-01T08:00:00Z',
            memberId: 'm1',
        );
        expect(key, 's1|2026-01-01T08:00:00Z|m1');
    });
}
