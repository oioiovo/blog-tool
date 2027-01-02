import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// 博客 app/globals.css 的明暗配色，转换为 sRGB。
class Tone {
  const Tone(this.dark);
  final bool dark;
  Color get bg => dark ? const Color(0xFF11161F) : const Color(0xFFF5F7F9);
  Color get fg => dark ? const Color(0xFFE4E8ED) : const Color(0xFF171F2E);
  Color get card => dark ? const Color(0xFF19202A) : const Color(0xFFFBFCFD);
  Color get primary => dark ? const Color(0xFF75AEF5) : const Color(0xFF1256B2);
  Color get muted => dark ? const Color(0xFF202731) : const Color(0xFFE7ECF0);
  Color get mutedFg => dark ? const Color(0xFF969FAB) : const Color(0xFF5C646F);
  Color get border => dark ? const Color(0xFF363E49) : const Color(0xFFD9DFE5);
  Color get accent => const Color(0xFFFAC463);
  Color get danger => dark ? const Color(0xFFFF6467) : const Color(0xFFE7000B);
  Color get selected =>
      dark ? const Color(0xFF263E5C) : const Color(0x151256B2);
  Color get hover => dark ? const Color(0xFF252F3C) : const Color(0xFFF0F2F6);
  Color get panel => dark ? const Color(0xFF1F2630) : const Color(0xFFFFFFFF);
  Color get warning => dark ? const Color(0xFFFAC463) : const Color(0xFF855400);
  Color get onPrimary =>
      dark ? const Color(0xFF11161F) : const Color(0xFFFFFFFF);
}

extension AppColors on BuildContext {
  Tone get tone => Tone(Theme.of(this).brightness == Brightness.dark);
}

const uiFont = 'Geist';
const monoFont = 'JetBrains Mono';
const chineseFallback = ['Noto Sans SC'];

TextStyle mono({
  double size = 13,
  Color? color,
  FontWeight weight = FontWeight.w400,
  double? height,
}) => TextStyle(
  fontFamily: monoFont,
  fontFamilyFallback: chineseFallback,
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height,
);

TextStyle sans({
  double size = 14,
  Color? color,
  FontWeight weight = FontWeight.w400,
  double? height,
}) => TextStyle(
  fontFamily: uiFont,
  fontFamilyFallback: chineseFallback,
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height,
);

OutlineInputBorder _outline(Color color) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(6),
  borderSide: BorderSide(color: color),
);

ThemeData buildTheme({Brightness brightness = Brightness.light}) {
  final tone = Tone(brightness == Brightness.dark);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: tone.primary,
        brightness: brightness,
      ).copyWith(
        primary: tone.primary,
        onPrimary: tone.onPrimary,
        surface: tone.card,
        onSurface: tone.fg,
        error: tone.danger,
      );
  return ThemeData(
    useMaterial3: true,
    fontFamily: uiFont,
    fontFamilyFallback: chineseFallback,
    colorScheme: scheme,
    scaffoldBackgroundColor: tone.card,
    dividerColor: tone.border,
    dividerTheme: DividerThemeData(color: tone.border, thickness: 1, space: 1),
    splashFactory: NoSplash.splashFactory,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: tone.primary,
      selectionColor: tone.primary.withValues(alpha: 0.23),
      selectionHandleColor: tone.primary,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      hintStyle: sans(size: 12, color: tone.mutedFg),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      border: _outline(tone.border),
      enabledBorder: _outline(tone.border),
      focusedBorder: _outline(tone.primary),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tone.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: tone.border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tone.primary,
      contentTextStyle: sans(size: 13, color: tone.onPrimary),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: tone.primary),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tone.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

MarkdownStyleSheet markdownSheet(BuildContext context) => MarkdownStyleSheet(
  p: sans(size: 16.5, height: 1.85, color: context.tone.fg),
  a: TextStyle(
    color: context.tone.primary,
    decoration: TextDecoration.underline,
  ),
  em: const TextStyle(fontStyle: FontStyle.italic),
  strong: const TextStyle(fontWeight: FontWeight.w600),
  h1: sans(size: 21, weight: FontWeight.w700, height: 1.4),
  h2: sans(size: 20, weight: FontWeight.w600, height: 1.4),
  h3: sans(size: 18, weight: FontWeight.w600),
  h4: sans(size: 16, weight: FontWeight.w600),
  code: mono(
    size: 14,
    color: context.tone.fg,
  ).copyWith(backgroundColor: context.tone.muted),
  codeblockDecoration: BoxDecoration(
    color: context.tone.card,
    border: Border.all(color: context.tone.border),
    borderRadius: BorderRadius.circular(8),
  ),

  blockquote: sans(
    size: 18,
    color: context.tone.fg,
    height: 1.7,
    weight: FontWeight.w500,
  ),
  blockquotePadding: const EdgeInsets.only(left: 20, top: 4, bottom: 4),
  blockquoteDecoration: BoxDecoration(
    border: Border(left: BorderSide(color: context.tone.accent, width: 2)),
  ),
  listBullet: sans(size: 14),
  listIndent: 24,
  blockSpacing: 20,
  h2Padding: const EdgeInsets.only(top: 24),
  tableHeadAlign: TextAlign.left,
  tableHead: sans(size: 14, weight: FontWeight.w600),
  tableBody: sans(size: 14),
  tableBorder: TableBorder.symmetric(
    outside: BorderSide(color: context.tone.border),
    inside: BorderSide(color: context.tone.border, width: 0.5),
  ),
  tableCellsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  horizontalRuleDecoration: BoxDecoration(
    border: Border(top: BorderSide(color: context.tone.border)),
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
      title: Text(title, style: sans(size: 14, weight: FontWeight.w600)),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: controller,
          autofocus: true,
          style: sans(size: 13),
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
            backgroundColor: action == '删除'
                ? context.tone.danger
                : context.tone.primary,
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
                ? context.tone.selected
                : _hover
                ? context.tone.hover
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
    return _highlight(text, style, _tokens, [
      context.tone.primary,
      context.tone.dark ? const Color(0xFFD2A8FF) : const Color(0xFF6F42C1),
      context.tone.dark ? const Color(0xFF79C0FF) : const Color(0xFF005CC5),
    ]);
  }
}

class CodeHighlighter extends SyntaxHighlighter {
  CodeHighlighter(this.tone);
  final Tone tone;
  static final _tokens = RegExp(
    r'''(//[^\n]*)|("[^"\n]*"|'[^'\n]*')|\b(public|private|void|class|int|if|else|val|var|final|static|const|return|fun|new|true|false|null|import|extends|for|while|async|await)\b''',
  );
  @override
  TextSpan format(String source) => _highlight(
    source,
    mono(size: 14, height: 1.625, color: tone.fg),
    _tokens,
    tone.dark
        ? const [Color(0xFF98A6BA), Color(0xFFA5D6FF), Color(0xFFFF9393)]
        : const [Color(0xFF59636E), Color(0xFF0A3069), Color(0xFFCF222E)],
  );
}
