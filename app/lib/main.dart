// 应用入口：ProviderScope 管状态，AuthGate 按会话把界面分流到认证屏或九屏外壳。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/home/home_shell.dart';

void main() {
  runApp(const ProviderScope(child: RelaxApp()));
}

class RelaxApp extends StatelessWidget {
  const RelaxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Relax',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
      home: const AuthGate(),
    );
  }
}
