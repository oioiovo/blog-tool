import 'dart:io';

import 'package:blog_admin/src/git_executable.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('macOS 跳过不可用的 Git，不调用 xcrun 入口', () async {
    final tried = <String>[];
    final chosen = await findMacGit((path) async {
      tried.add(path);
      return path.startsWith('/Applications/');
    });
    expect(chosen, '/Applications/Xcode.app/Contents/Developer/usr/bin/git');
    expect(tried, hasLength(2));
    expect(macGitCandidates, isNot(contains('/usr/bin/git')));
  });
  test('没有 Git 时给出安装提示', () async {
    await expectLater(
      findMacGit((_) async => false),
      throwsA(
        isA<ProcessException>().having(
          (e) => e.message,
          'message',
          contains('Command Line Tools'),
        ),
      ),
    );
  });
}
