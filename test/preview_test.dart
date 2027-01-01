import 'package:blog_admin/src/preview_blocks.dart';
import 'package:blog_admin/src/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  usePlatformChannel = true;
  testWidgets('仅 Mermaid 代码块触发图表渲染，保留箭头、语法提示和源代码', (t) async {
    const channel = MethodChannel('blog_admin/mermaid');
    final messenger = t.binding.defaultBinaryMessenger;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      requests.add(call.arguments['source'] as String);
      throw PlatformException(code: 'mermaid', message: '第 2 行');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final spacing = ReadingSpacing();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => SingleChildScrollView(
              child: MarkdownBody(
                data:
                    '## 标题\n\n普通段落\n\n> 引用\n\n- 内容\n\n```mermaid\nA --> B\n```\n\n~~~dart\nfinal a=1;\n~~~',
                styleSheet: markdownSheet(context),
                builders: {'pre': PreviewBlockBuilder()},
                paddingBuilders: {
                  for (final tag in ['p', 'li', 'blockquote', 'h2'])
                    tag: spacing,
                },
                selectable: true,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 350));
    await t.pump();
    expect(requests, ['A --> B']);
    expect(find.text('图表渲染失败\n第 2 行'), findsOneWidget);
    expect(find.text('A --> B'), findsOneWidget);
    expect(find.text('dart'), findsOneWidget);
  });
  testWidgets('编辑防抖、图表放大和切换主题重新渲染', (t) async {
    const channel = MethodChannel('blog_admin/mermaid');
    final messenger = t.binding.defaultBinaryMessenger;
    final icon = await rootBundle.load('assets/icon.png');
    final requests = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      requests.add("${call.arguments['source']}:${call.arguments['dark']}");
      return icon.buffer.asUint8List();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> show(String text, Brightness brightness) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness: brightness),
          themeAnimationDuration: Duration.zero,
          home: Scaffold(body: SizedBox.expand(child: MermaidChart(text))),
        ),
      );
    }

    await show('graph', Brightness.light);
    await show('graph LR; A-->B', Brightness.light);
    await t.pump(const Duration(milliseconds: 350));
    await t.pump();
    expect(requests, ['graph LR; A-->B:false']);
    await t.tap(find.byTooltip('放大图表'));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await t.tap(find.byTooltip('关闭图表'));
    await t.pumpAndSettle();
    await show('graph LR; A-->B', Brightness.dark);
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 350));
    expect(requests, ['graph LR; A-->B:false', 'graph LR; A-->B:true']);
  });
}
