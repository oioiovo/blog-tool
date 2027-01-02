import 'dart:io';
import 'package:blog_admin/src/portable_paths.dart';
import 'package:blog_admin/src/repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('发布树拒绝设备名、非法字符、过长路径和目录大小写冲突', () {
    for (final path in [
      'NUL.md',
      'com1.jpg',
      'notes/PRN/ok.md',
      'a:b',
      'a?b',
      'abc.',
      'abc ',
      r'a\b',
      '中' * 86,
      'folder/' * 40 + 'a.md',
    ]) {
      expect(
        () => checkPortablePaths([path]),
        throwsFormatException,
        reason: path,
      );
    }
    expect(
      () => checkPortablePaths(['posts/A/a.md', 'posts/a/b.md']),
      throwsFormatException,
    );
    expect(
      () => checkPortablePaths(['a/X.png', 'a/x.png']),
      throwsFormatException,
    );
    checkPortablePaths(['文章/中文.md', 'COM10.png', 'conclusion.md']);
  });
  test('导入图片统一处理保留名、大小写、不同内容和超长中文名', () {
    final root = Directory.systemTemp.createTempSync('portable');
    addTearDown(() => root.deleteSync(recursive: true));
    final repo = BlogRepo(root.path);
    expect(repo.saveImage('CON.png', [1]), '_CON.png');
    expect(repo.saveImage('con.PNG', [1]), '_CON.png');
    expect(repo.saveImage('con.png', [2]), '_con-1.png');
    expect(repo.saveImage('a:b.png', [3]), 'a_b.png');
    final saved = repo.saveImage('${"图" * 90}.png', [4]);
    expect(saved.endsWith('.png'), isTrue);
    checkPortablePaths(repo.listImages());
    expect(repo.listImages(), hasLength(4));
  });
}
