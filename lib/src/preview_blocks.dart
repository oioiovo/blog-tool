import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:path/path.dart' as p;

import 'ui.dart';
import 'windows_renderer.dart';

final _windowsRenderer = WindowsRenderer(
  p.join(p.dirname(Platform.resolvedExecutable), 'preview', 'BlogPreview.exe'),
);

@visibleForTesting
bool usePlatformChannel = !Platform.isWindows;

Future<Uint8List?> _render(
  String source, {
  bool svg = false,
  bool dark = false,
}) {
  if (!usePlatformChannel) {
    return _windowsRenderer.render(source, svg: svg, dark: dark);
  }
  return const MethodChannel('blog_admin/mermaid').invokeMethod<Uint8List>(
    svg ? 'renderSvg' : 'render',
    {'source': source, 'dark': dark},
  );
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
        final bytes = await _render(key.$1, dark: key.$2);
        if (bytes == null) throw const FormatException('图表为空');
        if (!mounted || key != _key) return;
        _cache[key] = bytes;
        if (_cache.length > 12) _cache.remove(_cache.keys.first);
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
            style: mono(color: context.tone.danger, size: 12),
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
    return ZoomableDiagram(bytes);
  }
}

class ZoomableDiagram extends StatelessWidget {
  const ZoomableDiagram(this.bytes, {super.key});
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '放大图表',
      child: MouseRegion(
        cursor: SystemMouseCursors.zoomIn,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(
              insetPadding: const EdgeInsets.all(20),
              backgroundColor: context.tone.card,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InteractiveViewer(
                    maxScale: 8,
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: IconButton(
                      tooltip: '关闭图表',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          child: Image.memory(
            bytes,
            fit: BoxFit.scaleDown,
            scale: 2,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
  }
}

class SvgPreview extends StatefulWidget {
  const SvgPreview(this.path, {super.key, this.fit, this.thumbnail = false});
  final BoxFit? fit;
  final bool thumbnail;
  final String path;

  @override
  State<SvgPreview> createState() => _SvgPreviewState();
}

class _SvgPreviewState extends State<SvgPreview> {
  late Future<Uint8List?> _bytes;

  Future<Uint8List?> _load() async {
    final source = await File(widget.path).readAsBytes();
    return _render(base64Encode(source), svg: true);
  }

  @override
  void initState() {
    super.initState();
    _bytes = _load();
  }

  @override
  void didUpdateWidget(SvgPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _bytes = _load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      }
      final bytes = snapshot.data;
      if (bytes == null) {
        if (widget.thumbnail) {
          return const Icon(Icons.broken_image_outlined, size: 18);
        }
        return Text(
          '无法渲染 SVG：${p.basename(widget.path)}\n${snapshot.error ?? ''}',
          style: mono(color: context.tone.danger),
        );
      }
      if (widget.fit != null) {
        return Image.memory(
          bytes,
          fit: widget.fit,
          cacheWidth: widget.thumbnail ? 132 : null,
        );
      }
      return ZoomableDiagram(bytes);
    },
  );
}
