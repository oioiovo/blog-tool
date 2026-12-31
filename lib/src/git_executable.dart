import 'dart:io';

import 'package:path/path.dart' as p;

// /usr/bin/git 是 xcrun 的入口，在 macOS App Sandbox 中不能运行。
const macGitCandidates = [
  '/Library/Developer/CommandLineTools/usr/bin/git',
  '/Applications/Xcode.app/Contents/Developer/usr/bin/git',
  '/opt/homebrew/bin/git',
  '/usr/local/bin/git',
];

Future<String> findMacGit(Future<bool> Function(String) available) async {
  for (final path in macGitCandidates) {
    if (await available(path)) return path;
  }
  throw const ProcessException(
    'git',
    [],
    '没有可用的 Git。请安装 Xcode Command Line Tools 或 Homebrew Git，然后重新打开应用。',
  );
}

Future<String> _resolve() async {
  if (!Platform.isMacOS) return 'git';
  return findMacGit((path) async {
    try {
      if (!await File(path).exists()) return false;
      final result = await Process.run(path, ['--version']);
      return result.exitCode == 0 &&
          result.stdout.toString().startsWith('git version ');
    } on ProcessException {
      return false;
    }
  });
}

final gitExecutable = _resolve();

Map<String, String> gitEnvironment(String executable) {
  if (!Platform.isMacOS) return {};
  final inherited = Platform.environment['PATH'] ?? '/usr/bin:/bin';
  return {'PATH': '${p.dirname(executable)}:$inherited'};
}
