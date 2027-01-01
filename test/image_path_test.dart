import 'dart:io';
import 'package:blog_admin/src/repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late BlogRepo repo;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync();
    repo = BlogRepo(tmp.path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File create(String name) =>
      File(p.joinAll([repo.imagesPath, ...name.split('/')]))
        ..createSync(recursive: true);
  test('嵌套同名图片按完整路径列出、查找和删除', () {
    final root = create('pic.png');
    final nested = create('posts/a/pic.png');
    expect(repo.listImages(), ['pic.png', 'posts/a/pic.png']);
    for (final ref in [
      '/images/posts/a/pic.png',
      '/blog/images/posts/a/pic.png?v=1#large',
      'images/posts/a/pic.png',
      nested.uri.toString(),
    ]) {
      expect(repo.localImagePath(ref), nested.path);
    }
    expect(repo.localImagePath('/images/posts/b/pic.png'), isNull);
    repo.deleteImage('posts/a/pic.png');
    expect(nested.existsSync(), isFalse);
    expect(root.existsSync(), isTrue);
  });
  test('中文、空格、括号和 URL 保留字符可往返', () {
    const name = 'posts/示例/图 (#1)%.svg';
    final file = create(name);
    final url = repo.imageUrl(name);
    expect(url, startsWith('/images/posts/'));
    expect(url, contains('%28%231%29'));
    expect(repo.localImagePath(url), file.path);
  });
  test('外部 URL、越界路径和符号链接不可读写', () {
    final outside = File('${tmp.path}/public/secret.png')
      ..createSync(recursive: true);
    create('pic.png');
    for (final ref in [
      'https://example.org/images/pic.png',
      '//example.org/images/pic.png',
      '/images/../secret.png',
      '/images/%2e%2e/secret.png',
      '/images/a%2Fpic.png',
      '/images/%FF',
    ]) {
      expect(repo.localImagePath(ref), isNull);
    }
    repo.deleteImage('../secret.png');
    if (!Platform.isWindows) {
      Link('${repo.imagesPath}/linked').createSync(outside.parent.path);
      expect(repo.localImagePath('/images/linked/secret.png'), isNull);
      expect(repo.listImages(), ['pic.png']);
      repo.deleteImage('linked/secret.png');
    }
    expect(outside.existsSync(), isTrue);
  });
}
