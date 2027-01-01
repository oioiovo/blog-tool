import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'src/app_shell.dart';
import 'src/github_account.dart';
import 'src/ui.dart';
import 'src/workspace.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BlogAdminApp());
}

class BlogAdminApp extends StatelessWidget {
  const BlogAdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '博客管理后台',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    darkTheme: buildTheme(brightness: Brightness.dark),
    themeMode: ThemeMode.system,
    home: const BootGate(),
  );
}

class BootGate extends StatefulWidget {
  const BootGate({super.key});
  @override
  State<BootGate> createState() => _BootGateState();
}

class _BootGateState extends State<BootGate> {
  final account = GitHubAccount();
  late Future<Workspace> _future = _open();
  String _status = '正在打开应用数据目录…';

  Future<Workspace> _open() async {
    final support = await getApplicationSupportDirectory();
    final data = Directory(p.join(support.path, 'BlogAdmin'));
    final exists = await Directory(p.join(data.path, 'repository')).exists();
    if (mounted) {
      setState(() => _status = exists ? '正在打开本地博客…' : '首次启动，正在从 GitHub 下载博客…');
    }
    await account.restore();
    return Workspace.open(data, token: () => account.token);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Workspace>(
    future: _future,
    builder: (context, snapshot) {
      final ws = snapshot.data;
      if (ws != null) {
        return AppShell(repo: ws.repo, workspace: ws, account: account);
      }
      return Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/icon.png', width: 64, height: 64),
                const SizedBox(height: 22),
                Text(
                  'oioiovo / blog',
                  style: sans(size: 20, weight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                if (snapshot.connectionState == ConnectionState.done &&
                    snapshot.hasError) ...[
                  SelectableText(
                    '博客初始化失败\n${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: () => setState(() => _future = _open()),
                    child: const Text('重试'),
                  ),
                ] else ...[
                  Text(_status, style: sans(color: context.tone.mutedFg)),
                  const SizedBox(height: 18),
                  const SizedBox(width: 240, child: LinearProgressIndicator()),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
