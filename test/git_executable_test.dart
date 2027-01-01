import 'package:blog_admin/src/git_executable.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('macOS 不走 xcrun 入口，跳过旧版本', () async {
    expect(macGitCandidates, isNot(contains('/usr/bin/git')));
    expect(
      await selectGit(
        macGitCandidates,
        (s) async => s.startsWith('/Applications/')
            ? GitStatus.ready
            : GitStatus.outdated,
      ),
      macGitCandidates[1],
    );
  });
  test('Windows 只查找绝对路径并支持用户和系统安装', () {
    expect(
      windowsGitCandidates({
        'PATH': r'.;"D:\Git Tools";D:\GIT TOOLS;bin',
        'ProgramFiles': r'C:\Program Files',
        'LOCALAPPDATA': r'C:\Users\示例\AppData\Local',
      }),
      [
        r'D:\Git Tools\git.exe',
        r'C:\Program Files\Git\cmd\git.exe',
        r'C:\Users\示例\AppData\Local\Programs\Git\cmd\git.exe',
      ],
    );
  });
  test('缺失、无法运行和过旧分别显示提示，重试时重新探测', () async {
    for (final item in [
      (<String>[], GitStatus.unavailable, '未找到'),
      (['git'], GitStatus.unavailable, '无法运行'),
      (['git'], GitStatus.outdated, '版本过低'),
    ]) {
      await expectLater(
        selectGit(item.$1, (_) async => item.$2),
        throwsA(
          isA<GitSetupError>().having(
            (e) => e.message,
            'message',
            contains(item.$3),
          ),
        ),
      );
    }
    expect(await selectGit(['git'], (_) async => GitStatus.ready), 'git');
  });
}
