import 'dart:io';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'src/app_shell.dart';
import 'src/repo.dart';
import 'src/ui.dart';

const _repository = MethodChannel('blog_admin/repository');

Future<BlogRepo?> _locate() async {
  final path = Platform.isMacOS
      ? await _repository.invokeMethod<String>('restore')
      : null;
  return BlogRepo.locate(authorizedPath: path);
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BlogAdminApp());
}

class BlogAdminApp extends StatelessWidget {
  const BlogAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '博客管理后台',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const BootGate(),
    );
  }
}

/// 先定位仓库，找不到时让用户手动选择并记住。
class BootGate extends StatefulWidget {
  const BootGate({super.key});

  @override
  State<BootGate> createState() => _BootGateState();
}

class _BootGateState extends State<BootGate> {
  late Future<BlogRepo?> _future = _locate();

  void _use(String path) {
    setState(() => _future = Future<BlogRepo?>.value(BlogRepo(path)));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BlogRepo?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _Splash();
        }
        final repo = snapshot.data;
        if (repo == null) return _RepoPicker(onPicked: _use);
        return AppShell(
          repo: repo,
          onReselect: () {
            setState(() => _future = Future<BlogRepo?>.value(null));
          },
        );
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Tone.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text('正在初始化...', style: mono(size: 13, color: Tone.mutedFg)),
          ],
        ),
      ),
    );
  }
}

class _RepoPicker extends StatelessWidget {
  const _RepoPicker({required this.onPicked});

  final ValueChanged<String> onPicked;

  Future<void> _pick(BuildContext context) async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: '选择博客仓库根目录',
      initialDirectory: Platform.isMacOS
          ? Platform.environment['BLOG_REPO'] ??
                BlogRepo.buildRootHint(Platform.resolvedExecutable)
          : null,
    );
    if (uri == null) return;
    final path = uri.toFilePath();
    if (!BlogRepo.isValidRoot(path)) {
      if (!context.mounted) return;
      showToast(context, '该目录缺少 content/posts 或 config');
      return;
    }
    if (Platform.isMacOS) {
      if (!BlogRepo.canOpenRepository(path)) {
        if (context.mounted) {
          showToast(context, '无法读写 .git，请授权博客主仓库根目录，勿选择工具目录或子目录');
        }
        return;
      }
      final saved = await _repository.invokeMethod<bool>('remember', path);
      if (saved != true && context.mounted) {
        showToast(context, '本次可以访问仓库，下次启动可能需要重新授权');
      }
    }
    await BlogRepo.remember(path);
    if (!context.mounted) return;
    onPicked(path);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Platform.isMacOS ? '请选择博客仓库并授权访问' : '未找到博客仓库',
                style: mono(size: 16, weight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Text(
                Platform.isMacOS
                    ? '请选择包含 .git、content/posts 和 config 的博客根目录。\n授权后，应用会记住这个目录。'
                    : '需要包含 content/posts 与 config 目录的仓库根目录。\n'
                          '也可以用环境变量 BLOG_REPO 指定。',
                textAlign: TextAlign.center,
                style: sans(size: 13, color: Tone.mutedFg, height: 1.7),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => _pick(context),
                style: FilledButton.styleFrom(
                  backgroundColor: Tone.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 18,
                  ),
                ),
                child: Text(
                  '选择仓库目录',
                  style: mono(size: 13, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
