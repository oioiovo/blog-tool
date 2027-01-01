import 'package:flutter/services.dart';
import 'dart:io';
import 'package:blog_admin/src/app_shell.dart';
import 'package:blog_admin/src/layout_preferences.dart';
import 'package:blog_admin/src/repo.dart';
import 'package:blog_admin/src/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory data;
  late BlogRepo repo;
  setUp(() {
    data = Directory.systemTemp.createTempSync('blog-layout-');
    repo = BlogRepo(
      '${data.path}/repo',
      drafts: Directory('${data.path}/drafts'),
    );
    Directory(repo.postsPath).createSync(recursive: true);
    File(repo.postFile('', 'first')).writeAsStringSync(
      '---\ntitle: Article\ndir: android/framework\n---\n## Hello',
    );
  });
  tearDown(() => data.deleteSync(recursive: true));

  Future<void> start(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildTheme(),
        darkTheme: buildTheme(brightness: Brightness.dark),
        themeMode: ThemeMode.system,
        home: AppShell(repo: repo),
      ),
    );
    await t.pumpAndSettle();
  }

  final sidebar = find.byKey(const ValueKey('article-sidebar'));
  final handle = find.byKey(const ValueKey('resize-sidebar'));
  testWidgets('拖动宽度、折叠目录、侧栏和图片库状态在重新启动后保留', (t) async {
    await t.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final folder = Directory('${repo.imagesPath}/posts/topic')
      ..createSync(recursive: true);
    for (final name in ['one', 'two']) {
      File('assets/icon.png').copySync('${folder.path}/$name.png');
    }
    await start(t);
    await t.drag(handle, const Offset(152, 0));
    await t.pumpAndSettle();
    final width = t.getSize(sidebar).width;
    expect(width, greaterThan(360));
    await t.tap(find.text('framework'));
    await t.pumpAndSettle();
    expect(find.text('Article'), findsNothing);
    await t.tap(find.textContaining('图片库'));
    await t.pumpAndSettle();
    await t.tap(find.text('posts'));
    await t.pumpAndSettle();
    await t.tap(find.text('topic'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byKey(const ValueKey('image:posts/topic/one.png')),
        matching: find.byType(Image),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('posts/topic/one.png'), findsOneWidget);
    await t.tap(find.byTooltip('下一张'));
    await t.pumpAndSettle();
    expect(find.text('posts/topic/two.png'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(find.text('posts/topic/one.png'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('切换侧栏'));
    await t.pumpAndSettle();
    await start(t);
    expect(sidebar, findsNothing);
    await t.tap(find.byTooltip('切换侧栏'));
    await t.pumpAndSettle();
    expect(t.getSize(sidebar).width, width);
    expect(find.text('Article'), findsNothing);
    expect(find.text('~/images'), findsOneWidget);
    expect(find.text('one.png'), findsOneWidget);
    expect(File('${repo.root}/layout.json').existsSync(), isFalse);
    await t.binding.setSurfaceSize(const Size(780, 600));
    await t.pumpAndSettle();
    expect(t.getSize(sidebar).width, lessThan(width));
    await t.binding.setSurfaceSize(const Size(480, 500));
    await t.pumpAndSettle();
    expect(handle, findsNothing);
    await t.binding.setSurfaceSize(const Size(1300, 800));
    await t.pumpAndSettle();
    expect(t.getSize(sidebar).width, width);
    await t.tap(handle);
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(t.getSize(sidebar).width, 272);
  });
  testWidgets('跟随系统明暗切换时保留编辑内容与选中标签', (t) async {
    final platform = t.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await start(t);
    await t.tap(find.text('Article'));
    await t.pumpAndSettle();
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.controller is MarkdownController,
    );
    await t.enterText(field, '# 未保存的内容');
    for (final mode in [Brightness.dark, Brightness.light]) {
      platform.platformBrightnessTestValue = mode;
      await t.pumpAndSettle();
      final context = t.element(field);
      expect(Theme.of(context).brightness, mode);
      expect(context.tone.dark, mode == Brightness.dark);
      expect(t.widget<TextField>(field).controller!.text, '# 未保存的内容');
      expect(find.byTooltip('未保存'), findsWidgets);
    }
  });
  testWidgets('保存当前文章或临时搜索不会改变手动收起的目录', (t) async {
    await t.binding.setSurfaceSize(const Size(1180, 760));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await start(t);
    await t.tap(find.text('Article'));
    await t.pumpAndSettle();
    await t.tap(find.text('framework'));
    await t.pumpAndSettle();
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    final search = find.widgetWithText(TextField, '搜索标题或文件名');
    await t.enterText(search, 'Article');
    await t.pumpAndSettle();
    expect(find.byTooltip('first.md'), findsOneWidget);
    await start(t);
    expect(find.text('framework'), findsOneWidget);
    expect(find.byTooltip('first.md'), findsNothing);
  });

  test('损坏的布局设置回退至默认值', () {
    File('${data.path}/layout.json').writeAsStringSync('{');
    final layout = LayoutPreferences(repo.drafts);
    expect(layout.widthFor(1180), 272);
    expect(layout.collapsed, isFalse);
  });
}
