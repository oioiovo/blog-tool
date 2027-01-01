import 'dart:io';
import 'package:blog_admin/src/publish_check.dart';
import 'package:blog_admin/src/repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('重复导入分配独立 ID，保留标题分类正文及原有文章', () {
    final tmp = Directory.systemTemp.createTempSync('import-test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final repo = BlogRepo(tmp.path);
    const source =
        '---\ntitle: "测试: 标题"\nslug: legacy\ndir: a/b\n---\n    code';
    final a = repo.importMarkdown(source, 'old.md', '');
    final b = repo.importMarkdown(source, 'old.md', '');
    expect(a.slug, matches(RegExp(r'^[a-z0-9]{12}$')));
    expect(a.fileSlug, a.slug);
    expect(b.slug, isNot(a.slug));
    final saved = repo.readPost('', a.slug);
    expect(saved.category, 'a/b');
    expect(saved.title, '测试: 标题');
    expect(saved.content, '    code');
    expect(repo.importMarkdown('body', '中文标题.md', 'notes').title, '中文标题');
  });
  test('拒绝无效的元数据', () {
    for (final entry in [
      'slug: x/y',
      'slug: 123',
      'date: 2025-02-29',
      'tags: invalid',
      'dir: ../a',
      'tags: [',
      'summary: {}',
    ]) {
      expect(
        () => PublishCheck().add(
          'content/posts/a.md',
          '---\ntitle: A\n$entry\n---\n',
        ),
        throwsFormatException,
        reason: entry,
      );
    }
  });
  test('识别旧文件名回退、带锚点的内链与图片，忽略代码块', () {
    final check = PublishCheck();
    check.add(
      'content/posts/Old File.md',
      '---\ntitle: 旧文\n---\n[全部](/blog/posts/) [文章](/blog/posts/new/#a)\n\n```\n[x](/posts/missing)\n```',
    );
    check.add(
      'content/posts/new.md',
      '---\ntitle: New\n---\n[旧文](/posts/old-file)\n![图](/blog/images/test.png)',
    );
    expect(() => check.verify({}), throwsFormatException);
    check.verify({'public/images/test.png'});
  });
}
