// 聊天屏：五态角标 + 乐观发送（手册 7.4）。界面不碰网络，只调 state 层。
// C1.9 已读状态：消息携带已读时间，已读消息降透明度显示，与 contracts 对齐。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/chat_controller.dart';
import '../../state/chat_state.dart';

const Map<ChatBadge, String> _badgeText = {
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '发送中',
  ChatBadge.offline: '离线',
  ChatBadge.gap: '有缺口',
  ChatBadge.error: '出错',
};

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty) {
      return;
    }
    _input.clear();
    await ref.read(chatControllerProvider.notifier).send(text);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('聊天'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                _badgeText[state.badge] ?? '',
                key: const Key('chatBadge'),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: state.messages.isEmpty
                ? const Center(
                    child: Text('还没有消息', key: Key('chatEmpty')),
                  )
                : ListView.builder(
                    key: const Key('chatList'),
                    itemCount: state.messages.length,
                    itemBuilder: (context, index) {
                      final m = state.messages[index];
                      final color = m.readAt == null
                          ? Theme.of(context).colorScheme.onSurface
                          : Theme.of(context).colorScheme.onSurface
                              .withValues(alpha: 0.55);
                      return ListTile(
                        title: Text(
                          m.content,
                          style: TextStyle(color: color),
                        ),
                        trailing: m.pending
                            ? const Icon(Icons.schedule, size: 16)
                            : null,
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('chatInput'),
                      controller: _input,
                      decoration: const InputDecoration(hintText: '说点什么'),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('chatSend'),
                    onPressed: _send,
                    child: const Text('发送'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
