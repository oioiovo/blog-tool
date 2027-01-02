import 'dart:convert';
import 'package:blog_admin/src/adaptive_header.dart';
import 'dart:io';
import 'package:blog_admin/src/doc.dart' show todayIso;

import 'package:blog_admin/src/app_shell.dart';
import 'package:blog_admin/src/posts_view.dart';
import 'package:blog_admin/src/repo.dart';
import 'package:blog_admin/src/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
      '---\ntitle: Hello World\nsummary: "原有手写摘要"\ndate: 2026-01-02\ndir: android/framework\ntags: ["a"]\n---\n\n## 小标题\n\n正文内容',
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
    expect(find.text('Hello World').hitTestable(), findsOneWidget);

    expect(find.byTooltip('hello.md'), findsOneWidget);
    await tester.tap(find.text('Hello World'));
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
    expect(saved, contains('title: "Hello Edited"'));
    expect(saved, isNot(contains('summary:')));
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
    expect(find.text('Hello World'), findsNothing);
    await tester.enterText(search, 'WORLD');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    expect(find.textContaining('android/framework'), findsOneWidget);
    expect(find.textContaining('2026-01-02'), findsOneWidget);
    expect(find.text('日期 YYYY-MM-DD'), findsNothing);
    expect(find.text('分类 dir'), findsNothing);
    expect(find.text('添加标签'), findsOneWidget);
    await tester.tap(find.textContaining('图片库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('sample.png'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();
    expect(find.text('未保存'), findsNothing);
    await tester.tap(find.byTooltip('插入文章'));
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
      contains('/images/sample.png'),
    );
    expect(find.text('已保存到本地'), findsOneWidget);
  });

  testWidgets('通过已有标签和回车添加，去重并按项移除，保存后保持标签数组', (tester) async {
    final repo = BlogRepo(tmp.path);
    File(
      repo.postFile('', 'other'),
    ).writeAsStringSync('---\ntitle: Other\ntags: [Android, Dart]\n---\n');
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    Future<void> add(String text) async {
      await tester.tap(find.widgetWithText(ActionChip, '添加标签'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        text,
      );
      await tester.pumpAndSettle();
    }

    await add('andr');
    expect(find.text('Dart'), findsNothing);
    await tester.tap(find.text('Android'));
    await tester.pumpAndSettle();
    await add(' android ');
    expect(find.text('文章已有此标签'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await add('  系统设计  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(3));
    await tester.tap(find.byTooltip('移除标签 a'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(2));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.readPost('notes', 'hello').tags, ['Android', '系统设计']);
  });

  testWidgets('隐藏和恢复公开展示保留文章 ID', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    final repo = BlogRepo(tmp.path);
    final original = repo.readPost('notes', 'hello');
    for (final hidden in [true, false]) {
      await tester.tap(find.byTooltip('文章操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(hidden ? '在博客中隐藏' : '恢复公开展示'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      final saved = repo.readPost('notes', 'hello');
      expect(saved.hidden, hidden);
      expect(saved.slug, original.slug);
      expect(saved.content, original.content);
      expect(
        find.byIcon(Icons.visibility_off_outlined),
        hidden ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('未保存的文章可从自动草稿恢复，保存后清理草稿', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'));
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
    await tester.tap(find.text('Hello World').last);
    await tester.pumpAndSettle();
    expect(find.text('草稿标题'), findsOneWidget);
    expect(find.byTooltip('未保存'), findsWidgets);
    await tester.tap(find.byTooltip('关闭标签').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留草稿并关闭'));
    await tester.pumpAndSettle();
    final draft = recovery.listSync().single as File;
    final values = jsonDecode(draft.readAsStringSync())['fields'] as List;
    values.removeLast(); // 模拟没有可见性设置的旧草稿
    expect(values, hasLength(6));
    values.insert(5, '旧草稿摘要');
    draft.writeAsStringSync(jsonEncode(values));
    final repo = BlogRepo(tmp.path);
    repo.movePost('notes', 'hello', 'notes/new');
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复到编辑器'));
    await tester.pumpAndSettle();
    expect(find.text('草稿标题'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(recovery.listSync(), isEmpty);
    final restored = repo.readPost('notes', 'hello');
    expect(restored.date, '2026-01-02');
    expect(restored.category, 'notes/new');
  });

  testWidgets('恢复一篇文章只更新相应标签，后台修改仍会阻止同步', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('README.md'));
    await tester.pumpAndSettle();
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.controller is MarkdownController,
    );
    await tester.enterText(field, '未保存的 README');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hello World').last);
    await tester.pumpAndSettle();
    final view = tester.state<PostsViewState>(find.byType(PostsView));
    expect(view.dirty, isTrue);
    expect(view.canRestore('content/README.md'), isFalse);
    const path = 'content/posts/notes/hello.md';
    expect(view.canRestore(path), isTrue);
    File(
      p.join(tmp.path, path),
    ).writeAsStringSync('---\ntitle: 旧版本\n---\n旧的正文');
    view.refreshArticle(path);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '旧的正文');
    await tester.tap(find.text('README'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '未保存的 README');
  });

  testWidgets('大纲支持选中标题并定位正文', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.controller is MarkdownController,
    );
    const body = '# 章一\n\n正文\n\n## 第二节\n\n文本';
    await tester.enterText(field, body);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('文章大纲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二节').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(field).controller!.selection.baseOffset,
      body.indexOf('##'),
    );
  });

  testWidgets('移入回收站后原文可恢复', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移入回收站'));
    await tester.pumpAndSettle();
    expect(find.text('Hello World'), findsNothing);
    await tester.tap(find.byTooltip('回收站'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('恢复文章'));
    await tester.pumpAndSettle();
    expect(find.text('Hello World'), findsOneWidget);
  });

  test('删除分类时逐篇备份，遇到同名文件拒绝覆盖，允许永久清理', () {
    final repo = BlogRepo(
      tmp.path,
      drafts: Directory(p.join(tmp.path, 'recovery')),
    );
    final input = File(repo.postFile('notes', 'hello'));
    final bytes = input.readAsBytesSync();
    repo.deleteDir('android');
    final item = repo.trash.single;
    expect(input.existsSync(), isFalse);
    input.writeAsStringSync('new');
    expect(() => repo.restoreTrash(item), throwsA(isA<FileSystemException>()));
    expect(input.readAsStringSync(), 'new');
    input.deleteSync();
    repo.restoreTrash(item);
    expect(input.readAsBytesSync(), bytes);
    repo.deletePost('notes', 'hello');
    repo.purgeTrash(repo.trash.single);
    expect(repo.trash, isEmpty);
  });

  test('按分类构建树，移动仅更新分类，显式根分类覆盖物理路径', () {
    final repo = BlogRepo(tmp.path);
    expect(repo.readTree().dirs.single.name, 'android');
    expect(repo.readTree().dirs.single.dirs.single.files.single.dir, 'notes');
    repo.movePost('notes', 'hello', '');
    expect(repo.readTree().files.single.fileSlug, 'hello');
    expect(repo.readPost('notes', 'hello').content, contains('正文内容'));
    expect(File(repo.postFile('', 'hello')).existsSync(), isFalse);
  });

  test('重命名与删除按分类边界处理，保留未分类文章和其他文件', () {
    final repo = BlogRepo(tmp.path);
    File(repo.postFile('notes', 'legacy')).writeAsStringSync('body');
    File(
      repo.postFile('', 'other'),
    ).writeAsStringSync('---\ndir: androidX\n---\nbody');
    final flat = File(repo.postFile('', 'flat'))
      ..writeAsStringSync(
        '---\r\ndir: android\r\nslug: "quoted"\r\n---\r\n\r\nbody',
      );
    expect(repo.readTree().dirs.first.count, 2);
    expect(
      () => repo.renameDir('android', 'android/sub'),
      throwsA(isA<FileSystemException>()),
    );
    repo.renameDir('android', 'dev/mobile');
    expect(
      flat.readAsStringSync(),
      '---\r\ndir: dev/mobile\r\nslug: "quoted"\r\n---\r\n\r\nbody',
    );
    expect(repo.readPost('notes', 'hello').category, 'dev/mobile/framework');
    repo.deleteDir('dev');
    expect(repo.readTree().count, 2);
    expect(repo.readPost('notes', 'legacy').category, 'notes');
    expect(repo.readPost('', 'other').category, 'androidX');
  });

  test('空目录只在本机保存', () {
    BlogRepo open() =>
        BlogRepo(tmp.path, drafts: Directory(p.join(tmp.path, 'drafts')));
    open().createDir('a/b');
    expect(open().readTree().allDirs.map((d) => d.path), contains('a/b'));
    expect(Directory(p.join(open().postsPath, 'a')).existsSync(), isFalse);
    open().deleteDir('a');
    expect(open().readTree().count, 1);
  });

  for (final label in ['framework', 'Hello World']) {
    testWidgets('右键按住再松开 $label 只弹出一层菜单', (tester) async {
      await pumpApp(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(label)),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('重命名'), findsOneWidget);
      expect(
        find.text('新建目录'),
        label == 'framework' ? findsOneWidget : findsNothing,
      );
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<String>), findsNothing);
    });
  }

  testWidgets('移动文章可选择根目录和子目录，当前目录禁用', (tester) async {
    File(
      BlogRepo(tmp.path).postFile('', 'other'),
    ).writeAsStringSync('---\ndir: android/framework\n---\nbody');
    await pumpApp(tester);
    final repo = BlogRepo(tmp.path);
    for (final path in ['', 'android/framework']) {
      await tester.tap(find.text('Hello World'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移动到...'));
      await tester.pumpAndSettle();
      expect(find.text('当前目录'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '移动'))
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(path.isEmpty ? '根目录' : 'framework'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('移动'));
      await tester.pumpAndSettle();
      expect(repo.readPost('notes', 'hello').category, path);
    }
  });

  testWidgets('同名文章使用不同 ID，新建弹窗只需输入标题', (tester) async {
    await pumpApp(tester);
    final repo = BlogRepo(tmp.path);
    final legacy = File(repo.postFile('notes', 'hello'));
    final before = legacy.readAsStringSync();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('新建文章').first);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('new-post-title')),
        '服务机制',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();
    }
    final posts = repo.readTree().files;
    expect(posts, hasLength(2));
    expect(posts.map((f) => f.slug).toSet(), hasLength(2));
    for (final post in posts) {
      expect(post.fileSlug, matches(RegExp(r'^[a-z0-9]{12}$')));
      expect(repo.readPost('', post.fileSlug).meta['slug'], post.fileSlug);
    }
    expect(legacy.readAsStringSync(), before);
  });

  testWidgets('旧文章展示原有链接，可复制 ID 与链接', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Hello World'));
    await tester.pumpAndSettle();
    expect(find.text('文章属性'), findsNothing);
    expect(find.text('摘要'), findsNothing);
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    for (final label in ['复制文章 ID', '复制访问链接']) {
      await tester.tap(find.byTooltip('文章操作'));
      await tester.pumpAndSettle();
      expect(find.text('在浏览器中打开'), findsOneWidget);
      expect(find.text('https://example.com/posts/hello/'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(copied, ['hello', 'https://example.com/posts/hello/']);
  });

  testWidgets('新建时分层选择目录，取消保留原目录及标题', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('新建文章').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new-post-title')),
      '测试标题',
    );
    await tester.tap(find.text('根目录'));
    await tester.pumpAndSettle();
    expect(find.text('当前目录'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '确定'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('framework').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(find.text('测试标题'), findsOneWidget);
    await tester.tap(find.text('根目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('framework').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('android/framework'), findsOneWidget);
  });

  testWidgets('右键新建文章', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('framework'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('新建文章'), findsNWidgets(2));

    await tester.tap(find.text('新建文章').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('new-post-title')),
      'New Post: 中文标题',
    );
    await tester.pumpAndSettle();
    expect(find.text('链接标识（slug）'), findsNothing);
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    final repo = BlogRepo(tmp.path);
    final post = repo
        .readTree()
        .allDirs
        .expand((d) => d.files)
        .singleWhere((f) => f.title == 'New Post: 中文标题');
    expect(post.dir, '');
    final created = repo.readPost('', post.fileSlug);
    expect(created.meta['slug'], post.fileSlug);
    expect(created.category, 'android/framework');
    expect(created.date, todayIso());
    expect(created.meta.containsKey('summary'), isFalse);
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
    await tester.tap(find.text('Hello World'));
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
    expect(find.text('Hello World').hitTestable(), findsOneWidget);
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
