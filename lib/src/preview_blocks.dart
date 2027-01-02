import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;

import 'local_image.dart';
import 'ui.dart';
import 'windows_renderer.dart';

final _windowsRenderer = WindowsRenderer(
  p.join(p.dirname(Platform.resolvedExecutable), 'preview', 'BlogPreview.exe'),
);

@visibleForTesting
bool usePlatformChannel = !Platform.isWindows;

Future<Uint8List?> _renderMermaid(String source, {bool dark = false}) {
  if (!usePlatformChannel) {
    return _windowsRenderer.render(source, dark: dark);
  }
  return const MethodChannel(
    'blog_admin/mermaid',
  ).invokeMethod<Uint8List>('render', {'source': source, 'dark': dark});
}

/// Decorate parsed blocks without rewriting the editable Markdown or code.
class ReadingSpacing extends MarkdownPaddingBuilder {
  final _nested = Expando<bool>();

  @override
  void visitElementBefore(md.Element element) {
    final children = element.children;
    if (children == null || children.isEmpty) return;
    if (element.tag == 'li' || element.tag == 'blockquote') {
      for (final child in children) {
        _nested[child] = true;
      }
    } else if (element.tag == 'p' &&
        _nested[element] != true &&
        !children.any((child) => child is md.Element && child.tag == 'img')) {
      children.insert(0, md.Text('　　'));
    } else if (element.tag == 'h2') {
      children.insert(0, md.Text('##  '));
    }
  }
}

class PreviewBlockBuilder extends MarkdownElementBuilder {
  @override
  // Keep flutter_markdown's inline stack balanced until the entire pre is replaced.
  Widget visitText(md.Text text, TextStyle? preferredStyle) =>
      const SizedBox.shrink();

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = element.children?.whereType<md.Element>().firstOrNull;
    final language = (code?.attributes['class'] ?? '').replaceFirst(
      'language-',
      '',
    );
    final chart = language.toLowerCase() == 'mermaid';
    final source = element.textContent.replaceFirst(RegExp(r'\n$'), '');
    final tone = context.tone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: tone.muted,
            border: Border(bottom: BorderSide(color: tone.border)),
          ),
          child: Text(
            language.isEmpty ? 'text' : language,
            style: mono(size: 12, color: tone.mutedFg),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: chart
              ? MermaidChart(source)
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  primary: false,
                  child: SelectableText.rich(
                    CodeHighlighter(tone).format(source),
                  ),
                ),
        ),
      ],
    );
  }
}

class MermaidChart extends StatefulWidget {
  const MermaidChart(this.source, {super.key});
  final String source;

  @override
  State<MermaidChart> createState() => _MermaidChartState();
}

class _MermaidChartState extends State<MermaidChart> {
  static final _cache = <(String, bool), Uint8List>{};
  static final _pending = <(String, bool), Future<Uint8List?>>{};
  static int _cacheBytes = 0;

  static Future<Uint8List?> _load((String, bool) key) async {
    try {
      final bytes = await _renderMermaid(key.$1, dark: key.$2);
      if (bytes != null && bytes.isNotEmpty) {
        _cache[key] = bytes;
        _cacheBytes += bytes.length;
        while (_cache.length > 48 || _cacheBytes > 24 * 1024 * 1024) {
          _cacheBytes -= _cache.remove(_cache.keys.first)!.length;
        }
      }
      return bytes;
    } finally {
      _pending.remove(key);
    }
  }

  Timer? _debounce;
  (String, bool)? _key;
  Uint8List? _image;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(MermaidChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  void _schedule() {
    final key = (widget.source, context.tone.dark);
    if (key == _key) return;
    _key = key;
    _debounce?.cancel();
    _error = null;
    _image = _cache.remove(key);
    if (_image != null) {
      _cache[key] = _image!;
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final bytes =
            _cache[key] ?? await _pending.putIfAbsent(key, () => _load(key));
        if (bytes == null || bytes.isEmpty) throw const FormatException('图表为空');
        if (!mounted || key != _key) return;
        setState(() => _image = bytes);
      } catch (e) {
        if (!mounted || key != _key) return;
        setState(
          () => _error = e is MissingPluginException
              ? '当前平台缺少图表渲染器'
              : e is PlatformException
              ? e.message ?? e.code
              : e.toString(),
        );
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _image;
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            '图表渲染失败\n$_error',
            style: sans(color: context.tone.danger, size: 12),
          ),
          const SizedBox(height: 12),
          SelectableText(widget.source, style: mono(color: context.tone.fg)),
        ],
      );
    }
    if (bytes == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return ZoomableImage(
      Image.memory(
        bytes,
        fit: BoxFit.scaleDown,
        scale: 2,
        filterQuality: FilterQuality.medium,
      ),
      expanded: Image.memory(bytes, fit: BoxFit.contain),
    );
  }
}
