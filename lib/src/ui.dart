import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// app/globals.css 的 :root 浅色主题，由 OKLCH 转为 sRGB。
class Tone {
  const Tone._();

  static const bg = Color(0xFFF5F7F9);
  static const fg = Color(0xFF171F2E);
  static const card = Color(0xFFFBFCFD);
  static const primary = Color(0xFF1256B2);
  static const muted = Color(0xFFE7ECF0);
  static const mutedFg = Color(0xFF5C646F);
  static const border = Color(0xFFD9DFE5);
  static const accent = Color(0xFFFAC463);
  static const danger = Color(0xFFE7000B);
  static const selected = Color(0x151256B2);
  static const hover = Color(0xFFF0F2F6);
}

/// 等宽字体按平台选择，避免依赖额外字体资源
final String monoFont = Platform.isWindows
    ? 'Consolas'
    : Platform.isMacOS
    ? 'Menlo'
    : 'DejaVu Sans Mono';

TextStyle mono({
  double size = 13,
  Color color = Tone.fg,
  FontWeight weight = FontWeight.w400,
  double? height,
}) => TextStyle(
  fontFamily: monoFont,
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height,
);

TextStyle sans({
  double size = 14,
  Color color = Tone.fg,
  FontWeight weight = FontWeight.w400,
  double? height,
}) =>
    TextStyle(fontSize: size, color: color, fontWeight: weight, height: height);

OutlineInputBorder _outline(Color color) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(6),
  borderSide: BorderSide(color: color),
);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Tone.primary).copyWith(
    primary: Tone.primary,
    surface: Tone.card,
    onSurface: Tone.fg,
    error: Tone.danger,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tone.card,
    dividerColor: Tone.border,
    dividerTheme: const DividerThemeData(
      color: Tone.border,
      thickness: 1,
      space: 1,
    ),
    splashFactory: NoSplash.splashFactory,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: Tone.primary,
      selectionColor: Color(0x331256B2),
      selectionHandleColor: Tone.primary,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      hintStyle: sans(size: 12, color: Tone.mutedFg),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      border: _outline(Tone.border),
      enabledBorder: _outline(Tone.border),
      focusedBorder: _outline(Tone.primary),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Tone.border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Tone.primary,
      contentTextStyle: mono(size: 13, color: Colors.white),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Tone.primary),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

MarkdownStyleSheet markdownSheet() => MarkdownStyleSheet(
  p: sans(size: 16, height: 1.85),
  a: const TextStyle(color: Tone.primary),
  em: const TextStyle(fontStyle: FontStyle.italic),
  strong: const TextStyle(fontWeight: FontWeight.w600),
  h1: sans(size: 21, weight: FontWeight.w700, height: 1.4),
  h2: sans(size: 22, weight: FontWeight.w700),
  h3: sans(size: 15.5, weight: FontWeight.w600),
  h4: sans(size: 14.5, weight: FontWeight.w600),
  code: mono(size: 12.5, color: Tone.fg).copyWith(backgroundColor: Tone.muted),
  codeblockDecoration: BoxDecoration(
    color: const Color(0xFF11161F),
    borderRadius: BorderRadius.circular(8),
  ),
  codeblockPadding: const EdgeInsets.all(14),
  blockquote: sans(size: 14, color: Tone.mutedFg, height: 1.7),
  blockquotePadding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
  blockquoteDecoration: const BoxDecoration(
    border: Border(left: BorderSide(color: Tone.border, width: 3)),
  ),
  listBullet: sans(size: 14),
  listIndent: 22,
  blockSpacing: 10,
  h2Padding: const EdgeInsets.only(bottom: 6),
  tableHead: sans(size: 13, weight: FontWeight.w600),
  tableBody: sans(size: 13),
  tableBorder: TableBorder.all(color: Tone.border),
  tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
  horizontalRuleDecoration: const BoxDecoration(
    border: Border(top: BorderSide(color: Tone.border)),
  ),
);

void showToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1800),
        width: 360,
      ),
    );
}

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
}) {
  final controller = TextEditingController(text: initial);
  controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: initial.length,
  );
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: mono(size: 14, weight: FontWeight.w600)),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: controller,
          autofocus: true,
          style: mono(size: 13),
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.of(ctx).pop(value),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

Future<bool> confirmDialog(
  BuildContext context,
  String message, {
  String action = '删除',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(message, style: sans(size: 14, height: 1.6)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      contentPadding: EdgeInsets.zero,
      content: const SizedBox.shrink(),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: action == '删除' ? Tone.danger : Tone.primary,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 目录树的一行：hover 高亮 + 左内边距缩进
class TreeRow extends StatefulWidget {
  const TreeRow({
    super.key,
    required this.depth,
    required this.child,
    this.active = false,
    this.onTap,
    this.onSecondaryTapUp,
  });

  final int depth;
  final Widget child;
  final bool active;
  final VoidCallback? onTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  @override
  State<TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<TreeRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onSecondaryTapUp: widget.onSecondaryTapUp,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: EdgeInsets.only(
            left: 6 + widget.depth * 14,
            right: 6,
            top: 8,
            bottom: 8,
          ),
          decoration: BoxDecoration(
            color: widget.active
                ? Tone.selected
                : _hover
                ? Tone.hover
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

TextSpan _highlight(
  String source,
  TextStyle? style,
  RegExp pattern,
  List<Color> colors,
) {
  final spans = <TextSpan>[];
  var offset = 0;
  for (final match in pattern.allMatches(source)) {
    if (match.start > offset) {
      spans.add(TextSpan(text: source.substring(offset, match.start)));
    }
    var group = 1;
    while (match[group] == null) {
      group++;
    }
    spans.add(
      TextSpan(
        text: match[0],
        style: TextStyle(color: colors[group - 1]),
      ),
    );
    offset = match.end;
  }
  spans.add(TextSpan(text: source.substring(offset)));
  return TextSpan(style: style, children: spans);
}

class MarkdownController extends TextEditingController {
  MarkdownController({super.text});
  static final _tokens = RegExp(
    r'^(#{1,6} .+|> .+)|(`[^`\n]+`|^```.*)|(\*\*[^*\n]+\*\*|!?\[[^\]\n]*\]\([^)\n]*\))',
    multiLine: true,
  );
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing &&
        value.isComposingRangeValid &&
        !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: true,
      );
    }
    return _highlight(text, style, _tokens, const [
      Tone.primary,
      Color(0xFF6F42C1),
      Color(0xFF005CC5),
    ]);
  }
}

class CodeHighlighter extends SyntaxHighlighter {
  static final _tokens = RegExp(
    r'''(//[^\n]*)|("[^"\n]*"|'[^'\n]*')|\b(public|private|void|class|int|if|else|val|var|final|static|const|return|fun|new|true|false|null|import|extends|for|while|async|await)\b''',
  );
  @override
  TextSpan format(String source) => _highlight(
    source,
    mono(size: 13, height: 1.7, color: const Color(0xFFE4E8ED)),
    _tokens,
    const [Color(0xFF98A6BA), Color(0xFFA5D6FF), Color(0xFFFF9393)],
  );
}
