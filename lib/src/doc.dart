import 'dart:convert';

/// 一篇文章的内存表示：frontmatter（保留原始键顺序与未知字段）+ 正文。
class PostDoc {
  PostDoc({
    required this.dir,
    required this.fileSlug,
    required this.meta,
    required this.content,
  });

  /// 相对 content/posts 的目录，根目录为 ''，否则形如 'frontend/vue'
  String dir;

  /// 磁盘上的文件名（不含 .md）
  String fileSlug;

  /// frontmatter 原始键值，值统一按字符串保存
  Map<String, String> meta;

  String content;

  bool get isNew => fileSlug.isEmpty;

  String get category =>
      (meta['dir'] ?? dir).split('/').where((s) => s.isNotEmpty).join('/');
  String get title => (meta['title'] ?? '').isEmpty ? fileSlug : meta['title']!;
  String get slug => (meta['slug'] ?? '').isEmpty
      ? fileSlug.toLowerCase().replaceAll(RegExp(r'\s+'), '-')
      : meta['slug']!;
  bool get hidden => meta['hidden']?.trim().toLowerCase() == 'true';
  set hidden(bool value) {
    if (value) {
      meta['hidden'] = 'true';
    } else {
      meta.remove('hidden');
    }
  }

  String get date => meta['date'] ?? '';
  List<String> get tags => parseTags(meta['tags']);

  /// 写入时把字段回填进 meta，未知字段（含 slug）原样保留。
  void applyMeta({
    required String title,
    required String date,
    required List<String> tags,
    required String dir,
  }) {
    meta['title'] = title;
    if (date.isEmpty) {
      meta.remove('date');
    } else {
      meta['date'] = date;
    }
    meta['tags'] = jsonEncode(tags);
    if (dir.isEmpty && this.dir.isEmpty) {
      meta.remove('dir');
    } else {
      meta['dir'] = dir;
    }
  }
}

/// 目录树节点
class DirNode {
  DirNode(this.name, this.path);

  final String name;

  /// 逻辑分类路径，'/' 分隔，根节点为 ''
  final String path;

  final List<DirNode> dirs = [];
  final List<PostBrief> files = [];

  int get count => files.length + dirs.fold<int>(0, (n, d) => n + d.count);
  Iterable<DirNode> get allDirs sync* {
    yield this;
    for (final d in dirs) {
      yield* d.allDirs;
    }
  }
}

class PostBrief {
  PostBrief({
    required this.dir,
    required this.fileSlug,
    required this.title,
    required this.date,
    required this.slug,
    this.hidden = false,
  });

  final String dir;
  final String fileSlug;
  final String title;
  final String date;
  final String slug;
  final bool hidden;
}

class ParsedDoc {
  ParsedDoc(this.meta, this.body);

  final Map<String, String> meta;
  final String body;
}

/// 解析 `---` 包裹的 frontmatter。与旧后台保持一致：逐行 key: value，单行值。
ParsedDoc splitFrontmatter(String raw) {
  var text = raw;
  if (text.startsWith('\ufeff')) text = text.substring(1);
  final lead = text.trimLeft();
  if (!lead.startsWith('---')) return ParsedDoc(<String, String>{}, raw);
  final rest = lead.substring(3);
  final end = rest.indexOf(RegExp(r'\r?\n---'));
  if (end < 0) return ParsedDoc(<String, String>{}, raw);

  final head = rest.substring(0, end);
  var body = rest.substring(end);
  // 跳过 "\n---"
  body = body.substring(body.indexOf('---') + 3);
  // 吃掉 frontmatter 与正文之间的空行
  body = body.replaceFirst(RegExp(r'^[\r\n]+'), '');

  final meta = <String, String>{};
  for (final line in head.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final idx = trimmed.indexOf(':');
    if (idx <= 0) continue;
    final key = trimmed.substring(0, idx).trim();
    if (key == 'summary') continue;
    var value = trimmed.substring(idx + 1).trim();
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
        if (first == '"' && (key == 'title' || key == 'slug')) {
          try {
            value = jsonDecode(value) as String;
          } on FormatException {
            value = value.substring(1, value.length - 1);
          }
        } else {
          value = value.substring(1, value.length - 1);
        }
      }
    }
    meta[key] = value;
  }
  return ParsedDoc(meta, body);
}

String buildFrontmatter(Map<String, String> meta, String body) {
  final buf = StringBuffer('---\n');
  meta.forEach((k, v) {
    if (k == 'summary') return;
    buf
      ..write(k)
      ..write(': ')
      ..write(switch (k) {
        'dir' => categoryValue(v),
        'title' || 'slug' => jsonEncode(v),
        _ => v,
      })
      ..write('\n');
  });
  buf
    ..write('---\n\n')
    ..write(body);
  return buf.toString();
}

/// tags 兼容 `["a","b"]` 与 `a, b` 两种写法
List<String> parseTags(String? raw) {
  final v = (raw ?? '').trim();
  if (v.isEmpty) return const [];
  if (v.startsWith('[') && v.endsWith(']')) {
    try {
      final decoded = jsonDecode(v);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {
      // 落到逗号分隔
    }
  }
  return v
      .replaceAll(RegExp(r'^\[|\]$'), '')
      .split(',')
      .map((t) => t.trim().replaceAll(RegExp(r'^["\x27]|["\x27]$'), ''))
      .where((t) => t.isNotEmpty)
      .toList();
}

String todayIso() {
  final now = DateTime.now();
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '${now.year}-$m-$d';
}

int wordCount(String text) =>
    text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

String categoryValue(String value) {
  if (value.isNotEmpty &&
      value
          .split('/')
          .any(
            (part) =>
                part.trim() != part ||
                part.isEmpty ||
                part == '.' ||
                part == '..' ||
                RegExp(r'[\x00-\x1f"\\]').hasMatch(part),
          )) {
    throw const FormatException('无效的分类路径');
  }
  return RegExp(r'^[a-zA-Z_][a-zA-Z0-9_/-]*$').hasMatch(value) &&
          !{'true', 'false', 'null'}.contains(value.toLowerCase())
      ? value
      : jsonEncode(value);
}
