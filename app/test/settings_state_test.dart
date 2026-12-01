// 设置屏 reducer 单测：对应 ui/src/screens/settings/reducer.test.ts 的每个分支。
// 同一个文件里带上服务端状态屏 reducer 的测试（statusReducer.test.ts 的镜像）。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart';
import 'package:relax_app/state/settings_state.dart';
import 'package:relax_app/state/status_state.dart';

SettingsState _loaded() {
  return settingsReduce(
    const SettingsState(),
    const SettingsRecycleLoaded(<RecycleItem>[
      RecycleItem(id: 'f1', name: 'a.jpg', recycledAt: '2026-11-01T00:00:00Z'),
      RecycleItem(id: 'f2', name: 'b.jpg', recycledAt: '2026-11-02T00:00:00Z'),
    ]),
  );
}

void main() {
  group('C5.5 能力控制', () {
    test('清空回收站仅 OWNER', () {
      expect(canClearRecycleBin(Role.owner), isTrue);
      expect(canClearRecycleBin(Role.admin), isFalse);
      expect(canClearRecycleBin(Role.member), isFalse);
      expect(canClearRecycleBin(Role.guest), isFalse);
    });

    test('恢复任意文件 OWNER + ADMIN', () {
      expect(canRestoreAnyFile(Role.owner), isTrue);
      expect(canRestoreAnyFile(Role.admin), isTrue);
      expect(canRestoreAnyFile(Role.member), isFalse);
      expect(canRestoreAnyFile(Role.guest), isFalse);
    });

    test('读审计日志仅 OWNER（只读页）', () {
      expect(canReadAuditLog(Role.owner), isTrue);
      expect(canReadAuditLog(Role.admin), isFalse);
      expect(canReadAuditLog(Role.member), isFalse);
      expect(canReadAuditLog(Role.child), isFalse);
      expect(canReadAuditLog(Role.guest), isFalse);
    });

    test('能力行按角色过滤，未知角色按访客处理', () {
      final ownerRows = visibleCapabilityRows(Role.owner).map((r) => r.key);
      final guestRows = visibleCapabilityRows(Role.guest).map((r) => r.key);
      expect(ownerRows, contains('read_audit_log'));
      expect(guestRows, isNot(contains('read_audit_log')));
      expect(guestRows, contains('read_files'));
      expect(Role.fromWire('ADMIN'), Role.admin);
      expect(Role.fromWire('WHATEVER'), Role.guest);
      expect(Role.fromWire(null), Role.guest);
    });
  });

  group('C5.5 回收站', () {
    test('加载回收站后角标回到已同步', () {
      final s = _loaded();
      expect(s.recycle, hasLength(2));
      expect(s.badge, ChatBadge.synced);
      expect(s.errorCode, isNull);
    });

    test('恢复后从列表移除并记动作', () {
      var s = _loaded();
      s = settingsReduce(s, const SettingsRestored('f1'));
      expect(s.recycle.map((i) => i.id), <String>['f2']);
      expect(s.lastAction, '已恢复');
      expect(s.badge, ChatBadge.synced);
    });

    test('清空后列表为空并记动作', () {
      var s = _loaded();
      s = settingsReduce(s, const SettingsCleared());
      expect(s.recycle, isEmpty);
      expect(s.lastAction, '回收站已清空');
    });

    test('清空只改列表与动作，不清掉既有错误码', () {
      var s = settingsReduce(const SettingsState(), const SettingsError(5005));
      s = settingsReduce(s, const SettingsCleared());
      expect(s.errorCode, 5005);
      expect(s.badge, ChatBadge.synced);
      expect(s.lastAction, '回收站已清空');
    });
  });

  group('C5.5 审计只读页 + 五态', () {
    const entry = AuditEntry(
      id: 1,
      actorId: 'owner',
      action: 'backup',
      targetType: 'system',
      targetId: 'b1',
      createdAt: '2026-11-01T00:00:00Z',
    );

    test('审计条目原样加载，不提供写入 action', () {
      final s = settingsReduce(
        const SettingsState(),
        const SettingsAuditLoaded(<AuditEntry>[entry]),
      );
      expect(s.audit.single.id, 1);
      expect(s.audit.single.action, 'backup');
      expect(s.badge, ChatBadge.synced);
    });

    test('setRole 只换角色', () {
      final s = settingsReduce(_loaded(), const SettingsSetRole(Role.admin));
      expect(s.role, Role.admin);
      expect(s.recycle, hasLength(2));
    });

    test('离线 / 缺口 / 错误 / 同步五态', () {
      var s = settingsReduce(const SettingsState(), const SettingsOffline());
      expect(s.badge, ChatBadge.offline);
      s = settingsReduce(s, const SettingsGap());
      expect(s.badge, ChatBadge.gap);
      s = settingsReduce(s, const SettingsError(5005));
      expect(s.badge, ChatBadge.error);
      expect(s.errorCode, 5005);
      s = settingsReduce(s, const SettingsSynced());
      expect(s.badge, ChatBadge.synced);
      expect(s.errorCode, isNull);
    });

    test('网络类错误码归入离线，游标过期归入缺口', () {
      for (final code in <int>[3001, 3002, 3003]) {
        final s = settingsReduce(const SettingsState(), SettingsError(code));
        expect(s.badge, ChatBadge.offline, reason: 'code=$code');
      }
      final gap = settingsReduce(
        const SettingsState(),
        const SettingsError(3004),
      );
      expect(gap.badge, ChatBadge.gap);
      expect(gap.errorCode, 3004);
    });

    test('重新加载回收站会清掉错误码', () {
      var s = settingsReduce(const SettingsState(), const SettingsError(5005));
      s = settingsReduce(
        s,
        const SettingsRecycleLoaded(<RecycleItem>[
          RecycleItem(
            id: 'f9',
            name: 'c.jpg',
            recycledAt: '2026-11-03T00:00:00Z',
          ),
        ]),
      );
      expect(s.errorCode, isNull);
      expect(s.recycle.single.id, 'f9');
    });
  });

  group('C5.6 serverStatusReduce 五态映射', () {
    const healthy = ServerStatusInfo(
      ok: true,
      complete: true,
      degradedCount: 0,
      version: '0.1.0',
      contractVersion: '1.0.0',
      certDaysRemaining: 300,
    );

    test('初始为已同步且无详情', () {
      const s = ServerStatusState();
      expect(s.badge, ChatBadge.synced);
      expect(s.info, isNull);
      expect(s.degraded, isNull);
    });

    test('全绿 doctor → synced', () {
      final s = serverStatusReduce(
        const ServerStatusState(),
        const StatusLoaded(healthy),
      );
      expect(s.badge, ChatBadge.synced);
      expect(s.info?.version, '0.1.0');
    });

    test('ok=false → offline 并保留详情', () {
      final s = serverStatusReduce(
        const ServerStatusState(),
        const StatusLoaded(
          ServerStatusInfo(
            ok: false,
            complete: false,
            degradedCount: 2,
            version: '0.1.0',
            contractVersion: '1.0.0',
          ),
        ),
      );
      expect(s.badge, ChatBadge.offline);
      expect(s.info?.ok, isFalse);
      expect(s.errorCode, isNull);
    });

    test('complete=false → gap 且 degraded 带条数', () {
      final s = serverStatusReduce(
        const ServerStatusState(),
        const StatusLoaded(
          ServerStatusInfo(
            ok: true,
            complete: false,
            degradedCount: 3,
            version: '0.1.0',
            contractVersion: '1.0.0',
          ),
        ),
      );
      expect(s.badge, ChatBadge.gap);
      expect(s.degraded, contains('3 项降级'));
    });

    test('网络错误码 → offline，其他错误码 → error', () {
      var s = serverStatusReduce(
        const ServerStatusState(),
        const StatusError(3001),
      );
      expect(s.badge, ChatBadge.offline);
      expect(s.errorCode, 3001);
      s = serverStatusReduce(s, const StatusError(5001));
      expect(s.badge, ChatBadge.error);
      expect(s.errorCode, 5001);
    });

    test('显式 offline 清错误码但保留 degraded', () {
      var s = serverStatusReduce(
        const ServerStatusState(),
        const StatusGap('备份>48h'),
      );
      s = serverStatusReduce(s, const StatusError(3001));
      s = serverStatusReduce(s, const StatusOffline());
      expect(s.badge, ChatBadge.offline);
      expect(s.errorCode, isNull);
      expect(s.degraded, '备份>48h');
    });

    test('显式 gap 带自定义 degraded 文案', () {
      final s = serverStatusReduce(
        const ServerStatusState(),
        const StatusGap('备份>48h'),
      );
      expect(s.badge, ChatBadge.gap);
      expect(s.degraded, '备份>48h');
    });

    test('转回全绿时清掉 degraded 与错误码', () {
      var s = serverStatusReduce(
        const ServerStatusState(),
        const StatusGap('备份>48h'),
      );
      s = serverStatusReduce(s, const StatusError(5001));
      s = serverStatusReduce(s, const StatusLoaded(healthy));
      expect(s.badge, ChatBadge.synced);
      expect(s.degraded, isNull);
      expect(s.errorCode, isNull);
    });
  });
}
