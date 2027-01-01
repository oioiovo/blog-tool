import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

// /usr/bin/git 是 xcrun 的入口，在 macOS App Sandbox 中不能运行。
const macGitCandidates = [
  '/Library/Developer/CommandLineTools/usr/bin/git',
  '/Applications/Xcode.app/Contents/Developer/usr/bin/git',
  '/opt/homebrew/bin/git',
  '/usr/local/bin/git',
];

enum GitStatus { ready, outdated, unavailable }

class GitSetupError implements Exception {
  GitSetupError(this.message);
  final String message;
  @override
  String toString() => message;
}

Iterable<String> windowsGitCandidates(Map<String, String> env) sync* {
  final unique = <String>{};
  for (final dir in [
    ...?env['PATH']?.split(';'),
    for (final key in ['ProgramW6432', 'ProgramFiles', 'ProgramFiles(x86)'])
      if (env[key] != null) p.windows.join(env[key]!, 'Git', 'cmd'),
    if (env['LOCALAPPDATA'] != null)
      p.windows.join(env['LOCALAPPDATA']!, 'Programs', 'Git', 'cmd'),
  ]) {
    final absolute = dir.trim().replaceAll('"', '');
    if (!p.windows.isAbsolute(absolute)) continue;
    final path = p.windows.join(absolute, 'git.exe');
    if (unique.add(path.toLowerCase())) yield path;
  }
}

Future<String> selectGit(
  Iterable<String> candidates,
  Future<GitStatus> Function(String) probe,
) async {
  bool outdated = false, found = false;
  for (final path in candidates) {
    found = true;
    final status = await probe(path);
    if (status == GitStatus.ready) return path;
    if (status == GitStatus.outdated) outdated = true;
  }
  throw GitSetupError(
    outdated
        ? 'Git 版本过低，请升级到支持 git merge-tree --write-tree 的版本。'
        : found
        ? '已找到 Git，但无法运行。请检查安装和执行权限。'
        : '未找到 Git。',
  );
}

Future<GitStatus> _probe(String path) async {
  try {
    final version = await Process.run(path, [
      '--version',
    ]).timeout(const Duration(seconds: 5));
    if (version.exitCode != 0 ||
        !version.stdout.toString().startsWith('git version ')) {
      return GitStatus.unavailable;
    }
    final help = await Process.run(
      path,
      ['merge-tree', '-h'],
      environment: {...gitEnvironment(path), 'LC_ALL': 'C'},
    ).timeout(const Duration(seconds: 5));
    final output = '${help.stdout} ${help.stderr}';
    return output.contains('--write-tree') && output.contains('--name-only')
        ? GitStatus.ready
        : GitStatus.outdated;
  } on ProcessException {
    return GitStatus.unavailable;
  } on TimeoutException {
    return GitStatus.unavailable;
  }
}

String? _selected;
Future<String> detectGit() async {
  _selected = null;
  final candidates = Platform.isMacOS
      ? macGitCandidates
      : Platform.isWindows
      ? windowsGitCandidates(Platform.environment)
      : (Platform.environment['PATH'] ?? '')
            .split(':')
            .where((dir) => p.isAbsolute(dir))
            .map((dir) => p.join(dir, 'git'));
  final path = await selectGit(
    candidates.where((file) => File(file).existsSync()),
    _probe,
  );
  _selected = path;
  return path;
}

Future<String> get gitExecutable =>
    _selected == null ? detectGit() : Future.value(_selected!);

Map<String, String> gitEnvironment(String executable) {
  if (!Platform.isMacOS) return {};
  final inherited = Platform.environment['PATH'] ?? '/usr/bin:/bin';
  return {'PATH': '${p.dirname(executable)}:$inherited'};
}
