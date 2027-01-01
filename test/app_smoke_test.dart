import 'package:blog_admin/src/adaptive_header.dart';
import 'dart:io';

import 'package:blog_admin/src/app_shell.dart';
import 'package:blog_admin/src/repo.dart';
import 'package:blog_admin/src/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('blog_admin_test');
    Directory(
      p.join(tmp.path, 'content', 'posts', 'notes'),
    ).createSync(recursive: true);
    Directory(p.join(tmp.path, 'config')).createSync(recursive: true);
    File(
      p.join(tmp.path, 'content', 'README.md'),
    ).writeAsStringSync('# 关于\n\n你好');
    File(
      p.join(tmp.path, 'content', 'posts', 'notes', 'hello.md'),
    ).writeAsStringSync(
      '---\ntitle: Hello World\ndate: 2026-01-02\ndir: android/framework\ntags: ["a"]\n---\n\n## 小标题\n\n正文内容',
    );
    File(
      p.join(tmp.path, 'config', 'site.json'),
    ).writeAsStringSync('{"name":"谌","url":"https://example.com"}');
    File(
      p.join(tmp.path, 'config', 'projects.json'),
    ).writeAsStringSync('[{"href":"https://github.com/a/b","showStars":true}]');
    File(p.join(tmp.path, 'config', 'about.json')).writeAsStringSync(
      '{"intro":["hi"],"stack":[{"group":"语言","items":"Dart"}],'
      '"experience":[{"period":"2022-07 — 至今","role":"工程师","org":"某公司"}]}',
    );
  });

  tearDown(() {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 上偶发句柄占用，临时目录交给系统清理
    }
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AppShell(
          repo: BlogRepo(
            tmp.path,
            drafts: Directory(p.join(tmp.path, "recovery")),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('打开文章、渲染预览并保存', (tester) async {
    await pumpApp(tester);

    expect(find.text('选择一篇文章开始编辑'), findsOneWidget);
    expect(find.text('hello.md').hitTestable(), findsOneWidget);

    await tester.tap(find.text('hello.md'));
    await tester.pumpAndSettle();

    expect(find.text('保存'), findsOneWidget);
    expect(find.byType(MarkdownBody), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Hello World'),
      'Hello Edited',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final saved = File(
      p.join(tmp.path, 'content', 'posts', 'notes', 'hello.md'),
    ).readAsStringSync();
    expect(saved, contains('title: Hello Edited'));
    expect(saved, contains('## 小标题'));
    // 分类字段属于 frontmatter，不能被文件所在目录覆盖
    expect(saved, contains('dir: android/framework'));
  });

  testWidgets('按标题筛选、图片插入和收起侧栏时保留编辑状态', (tester) async {
    final dir = Directory(p.join(tmp.path, 'public', 'images'))
      ..createSync(recursive: true);
    File(
      p.join(dir.path, 'sample.png'),
    ).writeAsBytesSync(File('assets/icon.png').readAsBytesSync());
    await pumpApp(tester);
    await tester.binding.setSurfaceSize(const Size(800, 600));
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, '搜索标题或文件名');
    await tester.enterText(search, 'missing');
    await tester.pumpAndSettle();
    expect(find.text('hello.md'), findsNothing);
    await tester.enterText(search, 'WORLD');
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello.md'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文章属性'));
    await tester.pumpAndSettle();
    expect(find.text('android/framework'), findsOneWidget);
    await tester.tap(find.textContaining('图片库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('sample.png'));
    await tester.pumpAndSettle();
    expect(find.text('未保存'), findsOneWidget);
    await tester.tap(find.byTooltip('切换侧栏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      File(
        p.join(tmp.path, 'content', 'posts', 'notes', 'hello.md'),
      ).readAsStringSync(),
      contains('/blog/images/sample.png'),
    );
    expect(find.text('已保存到本地'), findsOneWidget);
  });

  testWidgets('未保存的文章可从自动草稿恢复，保存后清理草稿', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('hello.md'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Hello World'),
      '草稿标题',
    );
    await tester.pump(const Duration(seconds: 1));
    final recovery = Directory(p.join(tmp.path, 'recovery'));
    expect(recovery.listSync(), hasLength(1));
    await tester.tap(find.text('README.md'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello.md'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复到编辑器'));
    await tester.pumpAndSettle();
    expect(find.text('草稿标题'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(recovery.listSync(), isEmpty);
  });

  test('移动文章不覆盖 frontmatter 分类', () {
    final repo = BlogRepo(tmp.path);
    repo.movePost('notes', 'hello', '');

    final moved = File(p.join(tmp.path, 'content', 'posts', 'hello.md'));
    expect(moved.existsSync(), isTrue);
    expect(
      File(
        p.join(tmp.path, 'content', 'posts', 'notes', 'hello.md'),
      ).existsSync(),
      isFalse,
    );
    expect(moved.readAsStringSync(), contains('dir: android/framework'));
  });

  test('目录改名只同步与旧路径匹配的 dir 字段', () {
    final repo = BlogRepo(tmp.path);
    File(
      p.join(tmp.path, 'content', 'posts', 'notes', 'linked.md'),
    ).writeAsStringSync('---\ntitle: Linked\ndir: notes\n---\n\nbody');

    repo.renameDir('notes', 'notes2');

    final decoupled = File(
      p.join(tmp.path, 'content', 'posts', 'notes2', 'hello.md'),
    ).readAsStringSync();
    expect(decoupled, contains('dir: android/framework'));

    final linked = File(
      p.join(tmp.path, 'content', 'posts', 'notes2', 'linked.md'),
    ).readAsStringSync();
    expect(linked, contains('dir: notes2'));
  });

  testWidgets('右键新建文章', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('notes'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('新建文章'), findsNWidgets(2));

    await tester.tap(find.text('新建文章').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'new-post');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(
      File(
        p.join(tmp.path, 'content', 'posts', 'notes', 'new-post.md'),
      ).existsSync(),
      isTrue,
    );
  });

  testWidgets('站点配置页读取三个配置文件', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('站点配置'));
    await tester.pumpAndSettle();

    expect(find.text('资料预览'), findsOneWidget);
    expect(find.text('https://example.com'), findsOneWidget);
    await tester.tap(find.text('工作经历'));
    await tester.pumpAndSettle();
    expect(find.text('工程师'), findsOneWidget);

    await tester.tap(find.text('保存全部'));
    await tester.pumpAndSettle();

    final about = File(
      p.join(tmp.path, 'config', 'about.json'),
    ).readAsStringSync();
    expect(about, contains('至今'));
    expect(about, contains('hi'));
  });

  testWidgets('不同窗口宽度均可直接发布及访问更多操作', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    HeaderAction? action;
    for (final w in [
      1440,
      1140,
      1139,
      1080,
      1079,
      900,
      800,
      790,
      789,
      760,
      759,
      650,
      570,
      569,
      520,
      480,
      360,
      320,
    ]) {
      await tester.binding.setSurfaceSize(Size(w.toDouble(), 500));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: AdaptiveHeader(
              root: 'demo',
              tab: 0,
              onTab: (_) {},
              onAction: (a) => action = a,
              busy: false,
              status: '草稿上传未完成',
              changed: 1234,
              accountLabel: 'GitHub 已连接',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Scrollable), findsNothing);
      expect(
        tester.getRect(find.text('发布')).right,
        lessThanOrEqualTo(w.toDouble()),
      );
      action = null;
      await tester.tap(find.text('发布'));
      expect(action, HeaderAction.publish);
    }
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub 已连接'), findsOneWidget);
    expect(find.text('拉取远端草稿'), findsOneWidget);
    await tester.tap(find.text('上传并同步草稿'));
    await tester.pumpAndSettle();
    expect(action, HeaderAction.upload);
  });

  testWidgets('切换窗口尺寸时文章编辑状态、目录及配置页仍可使用', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('hello.md'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Hello World'),
      '未保存的标题',
    );
    for (final size in [
      const Size(1024, 640),
      const Size(800, 600),
      const Size(760, 480),
      const Size(640, 420),
      const Size(480, 440),
      const Size(320, 360),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpAndSettle();
      expect(find.text('未保存的标题'), findsOneWidget);
      expect(find.text('保存').hitTestable(), findsOneWidget);
      expect(find.text('发布').hitTestable(), findsOneWidget);
    }
    await tester.tap(find.byTooltip('切换侧栏'));
    await tester.pumpAndSettle();
    expect(find.text('hello.md').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('收起目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换编辑模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分屏'));
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(MarkdownBody)).dy,
      greaterThan(
        tester
            .getTopLeft(find.widgetWithText(TextField, '在此输入 Markdown 正文'))
            .dy,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('站点配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('基本信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('工作经历').last);
    await tester.pumpAndSettle();
    expect(find.text('工程师'), findsOneWidget);
    expect(find.text('保存全部').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('文章'));
    await tester.binding.setSurfaceSize(const Size(1366, 768));
    await tester.pumpAndSettle();
    expect(find.text('未保存的标题'), findsOneWidget);
    expect(find.byType(MarkdownBody), findsOneWidget);
  });
}
