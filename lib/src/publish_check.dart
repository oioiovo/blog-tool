import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'doc.dart';

/// 对最终发布树做两遍检查，链接可以指向本次同时新增的文章。
class PublishCheck {
  final _ids = <String, String>{};
  final _links = <(String, String)>[];
  final _images = <(String, String)>[];

  void add(String name, String text) {
    final parsed = splitFrontmatter(text);
    if (name.startsWith('content/posts/')) {
      final header = RegExp(
        r'^\uFEFF?---[ \t]*\r?\n([\s\S]*?)\r?\n---[ \t]*(?:\r?\n|$)',
      ).firstMatch(text);
      if (header == null) throw const FormatException('缺少或未闭合的文章元数据');
      dynamic meta;
      try {
        meta = loadYaml(header[1]!);
      } on YamlException catch (e) {
        throw FormatException('YAML 格式错误：${e.message}');
      }
      if (meta is! Map ||
          meta['title'] is! String ||
          (meta['title'] as String).trim().isEmpty) {
        throw const FormatException('缺少文章标题或标题格式错误');
      }
      final slug =
          meta['slug'] ??
          p.posix
              .basenameWithoutExtension(name)
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), '-');
      if (slug is! String || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(slug)) {
        throw const FormatException('文章 ID 应为非空英文、数字、短横线或下划线组成的字符串');
      }
      final previous = _ids[slug];
      if (previous != null) {
        throw FormatException('文章 ID 重复：$slug，与 $previous 冲突');
      }
      _ids[slug] = name;
      final date = meta['date'];
      if (date != null &&
          (date is! String ||
              !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(date) ||
              DateTime.tryParse(date)?.toIso8601String().split('T').first !=
                  date)) {
        throw const FormatException('日期无效，请使用 YYYY-MM-DD');
      }
      final tags = meta['tags'];
      if (tags != null &&
          (tags is! List || tags.any((tag) => tag is! String))) {
        throw const FormatException('标签应为字符串列表');
      }
      for (final key in ['dir', 'summary']) {
        if (meta[key] != null && meta[key] is! String) {
          throw FormatException('$key 应为字符串');
        }
      }
      categoryValue(meta['dir'] ?? '');
    }
    if (!parsed.body.contains('/posts/') && !parsed.body.contains('/images/')) {
      return;
    }
    final document = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored);
    _collect(name, document.parseLines(parsed.body.split('\n')));
  }

  void _collect(String name, List<md.Node> nodes) {
    for (final element in nodes.whereType<md.Element>()) {
      if (element.tag == 'a' || element.tag == 'img') {
        final url =
            element.attributes['href'] ?? element.attributes['src'] ?? '';
        final uri = Uri.tryParse(url);
        if (uri == null || uri.hasScheme || uri.hasAuthority) continue;
        final path = uri.path.replaceFirst(RegExp(r'^/blog/'), '/');
        if (path.startsWith('/posts/') && path != '/posts/') {
          _links.add((
            name,
            Uri.decodeComponent(
              path.substring(7).replaceFirst(RegExp(r'/$'), ''),
            ),
          ));
        } else if (path.startsWith('/images/')) {
          _images.add((name, 'public${Uri.decodeComponent(path)}'));
        }
      }
      if (element.children != null) _collect(name, element.children!);
    }
  }

  void verify(Set<String> files) {
    for (final (source, id) in _links) {
      if (!_ids.containsKey(id)) throw FormatException('$source 的文章链接不存在：$id');
    }
    for (final (source, image) in _images) {
      if (!files.contains(image)) {
        throw FormatException('$source 引用的图片缺失：$image');
      }
    }
  }
}
