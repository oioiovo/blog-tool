import 'dart:io';

import 'package:blog_admin/src/repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('blog-grant-');
    Directory('${root.path}/content/posts').createSync(recursive: true);
    Directory('${root.path}/config').createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));
  test('仅目录可见不能代替仓库授权', () async {
    expect(BlogRepo.isValidRoot(root.path), isTrue);
    expect(await BlogRepo.locate(requireGrant: true), isNull);
    expect(
      await BlogRepo.locate(requireGrant: true, authorizedPath: root.path),
      isNull,
    );
  });
  test('恢复授权后检查 Git 读写权限且不留下临时文件', () async {
    final git = Directory('${root.path}/.git')..createSync();
    final head = File('${git.path}/HEAD')
      ..writeAsStringSync('ref: refs/heads/main\n');
    final repo = await BlogRepo.locate(
      requireGrant: true,
      authorizedPath: root.path,
    );
    expect(repo?.root, root.path);
    expect(git.listSync().map((e) => e.path), [head.path]);
    expect(head.readAsStringSync(), 'ref: refs/heads/main\n');
  });
}
