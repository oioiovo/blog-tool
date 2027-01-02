import 'package:flutter/foundation.dart' show listEquals;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'doc.dart';
import 'portable_paths.dart';

/// 博客仓库访问层：所有读写都走 dart:io，不依赖本地 HTTP 服务。
class BlogRepo {
  BlogRepo(this.root, {this.drafts});
  final String root;
  final Directory? drafts;
  String get postsPath => p.join(root, 'content', 'posts');
  String get imagesPath => p.join(root, 'public', 'images');
  String get readmePath => p.join(root, 'content', 'README.md');
  String configPath(String name) => p.join(root, 'config', '$name.json');

  static bool _looksLikeRepo(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return false;
    return Directory(p.join(dir, 'content', 'posts')).existsSync() &&
        Directory(p.join(dir, 'config')).existsSync();
  }

  static bool isValidRoot(String dir) => _looksLikeRepo(dir);

  // ---------- 路径安全 ----------

  String postFile(String dir, String fileSlug) {
    final base = p.normalize(postsPath);
    final target = p.normalize(
      p.joinAll([
        base,
        ...dir.split('/').where((s) => s.isNotEmpty),
        '$fileSlug.md',
      ]),
    );
    if (!p.isWithin(base, target)) {
      throw const FileSystemException('非法的文章路径');
    }
    return target;
  }

  File? get _categories => drafts == null
      ? null
      : File(p.join(drafts!.parent.path, 'categories.json'));
  late final Set<String> _created = _loadCategories();
  Set<String> _loadCategories() {
    final file = _categories;
    if (file == null || !file.existsSync()) return {};
    return (jsonDecode(file.readAsStringSync()) as List).cast<String>().toSet();
  }

  void _saveCategories() {
    final file = _categories;
    if (file == null) return;
    file.parent.createSync(recursive: true);
    File(
      '${file.path}.tmp',
    ).writeAsStringSync(jsonEncode(_created.toList()), flush: true);
    File('${file.path}.tmp').renameSync(file.path);
  }

  List<String>? _tagSuggestions;
  List<String> tagSuggestions() {
    if (_tagSuggestions == null) readTree();
    return _tagSuggestions!;
  }

  DirNode readTree() {
    final frequency = <String, int>{};
    final root = DirNode('', '');
    final nodes = {'': root};
    DirNode ensure(String path) {
      var node = root;
      for (final part in path.split('/').where((s) => s.isNotEmpty)) {
        final key = node.path.isEmpty ? part : '${node.path}/$part';
        node = nodes.putIfAbsent(key, () {
          final child = DirNode(part, key);
          node.dirs.add(child);
          return child;
        });
      }
      return node;
    }

    for (final path in _created) {
      ensure(path);
    }
    void scan(Directory folder, String physical) {
      if (!folder.existsSync()) return;
      for (final entry in folder.listSync(followLinks: false)) {
        final name = p.basename(entry.path);
        if (name.startsWith('.')) continue;
        if (entry is Directory) {
          scan(entry, physical.isEmpty ? name : '$physical/$name');
        } else if (entry is File && name.endsWith('.md')) {
          final doc = readPost(physical, name.substring(0, name.length - 3));
          for (final tag in doc.tags) {
            frequency[tag] = (frequency[tag] ?? 0) + 1;
          }
          ensure(doc.category).files.add(
            PostBrief(
              dir: physical,
              fileSlug: doc.fileSlug,
              title: doc.title,
              hidden: doc.hidden,
              slug: doc.slug,
              date: doc.date,
            ),
          );
        }
      }
    }

    scan(Directory(postsPath), '');
    for (final node in nodes.values) {
      node.dirs.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      node.files.sort((a, b) => b.date.compareTo(a.date));
    }
    _tagSuggestions = frequency.keys.toList()
      ..sort((a, b) {
        final byCount = frequency[b]!.compareTo(frequency[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return root;
  }

  String newPostId() {
    const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    final used = {
      for (final folder in readTree().allDirs)
        for (final file in folder.files) ...[
          file.fileSlug.toLowerCase(),
          file.slug.toLowerCase(),
        ],
    };
    while (true) {
      final id = List.generate(
        12,
        (_) => alphabet[random.nextInt(alphabet.length)],
      ).join();
      if (!used.contains(id)) return id;
    }
  }

  PostDoc importMarkdown(String source, String filename, String category) {
    final parsed = splitFrontmatter(source);
    final id = newPostId();
    final doc = PostDoc(
      dir: '',
      fileSlug: id,
      meta: {...parsed.meta, 'slug': id},
      content: parsed.body,
    );
    final title = parsed.meta['title']?.trim() ?? '';
    doc.applyMeta(
      title: title.isEmpty ? p.basenameWithoutExtension(filename) : title,
      date: doc.date.isEmpty ? todayIso() : doc.date,
      tags: doc.tags,
      dir: parsed.meta['dir'] ?? category,
    );
    writePost(doc);
    return doc;
  }

  String postUrl(String id) {
    final site = readConfig('site');
    final url = site is Map ? site['url']?.toString().trim() ?? '' : '';
    final base = url.isEmpty ? '/blog' : url.replaceFirst(RegExp(r'/+$'), '');
    return '$base/posts/${Uri.encodeComponent(id)}/';
  }

  PostDoc readPost(String dir, String fileSlug) {
    final parsed = splitFrontmatter(_readText(postFile(dir, fileSlug)));
    return PostDoc(
      dir: dir,
      fileSlug: fileSlug,
      meta: parsed.meta,
      content: parsed.body,
    );
  }

  void writePost(PostDoc doc, {String? oldDir, String? oldSlug}) {
    final target = postFile(doc.dir, doc.fileSlug);
    if (File(target).existsSync() &&
        (oldSlug != doc.fileSlug || oldDir != doc.dir)) {
      throw FileSystemException('已有同名文章，请换一个文件名', target);
    }
    File(target).parent.createSync(recursive: true);
    File(target).writeAsStringSync(buildFrontmatter(doc.meta, doc.content));
    if (oldSlug != null && (oldDir != doc.dir || oldSlug != doc.fileSlug)) {
      final oldFile = File(postFile(oldDir ?? '', oldSlug));
      if (oldFile.existsSync() &&
          p.normalize(oldFile.path) != p.normalize(target)) {
        oldFile.deleteSync();
      }
    }
  }

  Directory get _bin =>
      Directory(p.join(drafts?.parent.path ?? root, '.post-trash'));
  List<TrashItem> get trash {
    if (!_bin.existsSync()) return [];
    final items = <TrashItem>[];
    for (final file in _bin.listSync(followLinks: false).whereType<File>()) {
      if (!file.path.endsWith('.json')) continue;
      final data = jsonDecode(file.readAsStringSync()) as Map;
      items.add((
        file: file,
        dir: data['dir'] as String,
        slug: data['slug'] as String,
        time: file.lastModifiedSync(),
        bytes: base64Decode(data['body']),
      ));
    }
    return items..sort((a, b) => b.time.compareTo(a.time));
  }

  void deletePost(String dir, String fileSlug) {
    final file = File(postFile(dir, fileSlug));
    if (!file.existsSync()) return;
    _bin.createSync(recursive: true);
    final key =
        '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
    final temp = File(p.join(_bin.path, '$key.tmp'));
    temp.writeAsStringSync(
      jsonEncode({
        'dir': dir,
        'slug': fileSlug,
        'body': base64Encode(file.readAsBytesSync()),
      }),
      flush: true,
    );
    temp.renameSync(p.join(_bin.path, '$key.json'));
    file.deleteSync();
  }

  void restoreTrash(TrashItem item) {
    final file = File(postFile(item.dir, item.slug));
    final doc = PostDoc(
      dir: item.dir,
      fileSlug: item.slug,
      meta: splitFrontmatter(
        utf8.decode(item.bytes, allowMalformed: true),
      ).meta,
      content: '',
    );
    if (file.existsSync() ||
        readTree().allDirs
            .expand((d) => d.files)
            .any((f) => f.slug == doc.slug)) {
      throw const FileSystemException('文件或文章 ID 已存在，未覆盖现有文章');
    }
    file.parent.createSync(recursive: true);
    file.createSync(exclusive: true);
    try {
      file.writeAsBytesSync(item.bytes, flush: true);
    } catch (_) {
      file.deleteSync();
      rethrow;
    }
    item.file.deleteSync();
  }

  File? draftFile(String path) => drafts == null
      ? null
      : File(
          p.join(drafts!.path, '${base64Url.encode(utf8.encode(path))}.json'),
        );

  void purgeTrash(TrashItem item) {
    if (!File(postFile(item.dir, item.slug)).existsSync()) {
      final draft = draftFile('${item.dir}/${item.slug}');
      if (draft != null && draft.existsSync()) draft.deleteSync();
    }
    item.file.deleteSync();
  }

  // 只改分类行，避免重新序列化其他元数据与正文。
  void movePost(String dir, String fileSlug, String targetDir) {
    final field = 'dir: ${categoryValue(targetDir)}';
    final file = File(postFile(dir, fileSlug));
    final raw = file.readAsStringSync();
    final nl = raw.contains('\r\n') ? '\r\n' : '\n';
    final start = RegExp(r'^\s*---(?=\r?\n)').firstMatch(raw);
    final end = start == null
        ? -1
        : raw.indexOf(RegExp(r'\r?\n---'), start.end);
    if (end < 0) {
      file.writeAsStringSync('---$nl$field$nl---$nl$nl$raw');
      return;
    }
    final head = raw.substring(0, end);
    final key = RegExp(r'^dir[ \t]*:[^\r\n]*', multiLine: true);
    final updated = key.hasMatch(head)
        ? head.replaceFirst(key, field)
        : '$head$nl$field';
    file.writeAsStringSync(updated + raw.substring(end));
  }

  void _checkNew(String path, DirNode tree) {
    categoryValue(path);
    if (path.isEmpty || tree.allDirs.any((d) => d.path == path)) {
      throw const FileSystemException('目录名为空或已存在');
    }
  }

  void createDir(String rel) {
    _checkNew(rel, readTree());
    _created.add(rel);
    _saveCategories();
  }

  DirNode _subtree(DirNode tree, String path) {
    if (path.isEmpty) throw const FileSystemException('不能操作根目录');
    return tree.allDirs.firstWhere(
      (d) => d.path == path,
      orElse: () => throw const FileSystemException('目录不存在'),
    );
  }

  void renameDir(String oldRel, String newRel) {
    final tree = readTree();
    final source = _subtree(tree, oldRel);
    _checkNew(newRel, tree);
    if (newRel.startsWith('$oldRel/')) {
      throw const FileSystemException('不能移动到子目录');
    }
    for (final node in source.allDirs) {
      final target = newRel + node.path.substring(oldRel.length);
      for (final post in node.files) {
        movePost(post.dir, post.fileSlug, target);
      }
      if (_created.remove(node.path)) _created.add(target);
    }
    _saveCategories();
  }

  void deleteDir(String rel) {
    for (final node in _subtree(readTree(), rel).allDirs) {
      for (final post in node.files) {
        deletePost(post.dir, post.fileSlug);
      }
      _created.remove(node.path);
    }
    _saveCategories();
  }

  // ---------- 图片 ----------

  List<String> listImages() {
    final dir = Directory(imagesPath);
    if (!dir.existsSync() || FileSystemEntity.isLinkSync(dir.path)) {
      return const [];
    }
    final names =
        dir
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .map((f) => p.split(p.relative(f.path, from: dir.path)).join('/'))
            .where(
              (n) => RegExp(
                r'\.(png|jpe?g|gif|webp|svg)$',
                caseSensitive: false,
              ).hasMatch(n),
            )
            .toList()
          ..sort();
    return names;
  }

  String saveImage(String name, List<int> bytes) {
    final dir = Directory(imagesPath)..createSync(recursive: true);
    final stem = imageStem(p.posix.basenameWithoutExtension(name));
    final ext = p.posix.extension(name);
    final existing = {
      for (final entry in dir.listSync(followLinks: false))
        p.basename(entry.path).toLowerCase(): entry,
    };
    var candidate = '$stem$ext';
    for (var i = 1; ; i++) {
      final entry = existing[candidate.toLowerCase()];
      if (entry == null) break;
      if (entry is File && listEquals(entry.readAsBytesSync(), bytes)) {
        return p.basename(entry.path);
      }
      candidate = '$stem-$i$ext';
    }
    checkPortablePaths(['public/images/$candidate']);
    File(p.join(dir.path, candidate)).writeAsBytesSync(bytes);
    return candidate;
  }

  void deleteImage(String name) {
    final path = _imageFile(name);
    if (path != null) File(path).deleteSync();
  }

  // Names in the library are unescaped paths relative to public/images.
  String? _imageFile(String name) {
    final parts = name.split('/');
    if (parts.any(
      (part) =>
          part.isEmpty ||
          part == '.' ||
          part == '..' ||
          part.contains('\\') ||
          part.contains('\u0000') ||
          p.isAbsolute(part),
    )) {
      return null;
    }
    var current = imagesPath;
    if (FileSystemEntity.isLinkSync(current)) return null;
    for (final part in parts) {
      current = p.join(current, part);
      if (FileSystemEntity.isLinkSync(current)) return null;
    }
    return File(current).existsSync() ? current : null;
  }

  String? localImagePath(String ref) {
    try {
      final uri = Uri.tryParse(ref);
      if (uri == null ||
          uri.hasAuthority && uri.host.isNotEmpty ||
          uri.hasScheme && uri.scheme != 'file') {
        return null;
      }
      final parts = uri.pathSegments;
      if (parts.any((part) => part.contains('/'))) return null;
      final marker = parts.indexOf('images');
      if (marker < 0 && (uri.hasScheme || uri.hasAbsolutePath)) return null;
      return _imageFile(parts.skip(marker + 1).join('/'));
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  // The blog adds its own deployment base path when rendering Markdown.
  String imageUrl(String name) =>
      '/images/${name.split('/').map((part) => Uri.encodeComponent(part).replaceAll('(', '%28').replaceAll(')', '%29')).join('/')}';

  // ---------- README ----------

  String readReadme() => _readText(readmePath);

  void writeReadme(String content) {
    File(readmePath)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  // ---------- 站点配置 ----------

  dynamic readConfig(String name) {
    final file = File(configPath(name));
    if (!file.existsSync()) return null;
    final text = file.readAsStringSync();
    if (text.trim().isEmpty) return null;
    return jsonDecode(text);
  }

  void writeConfig(String name, dynamic value) {
    final file = File(configPath(name));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(value)}\n',
    );
  }

  String _readText(String path) {
    final file = File(path);
    if (!file.existsSync()) return '';
    try {
      return file.readAsStringSync();
    } on FileSystemException {
      // 非 UTF-8 内容按 latin1 兜底，避免整树读取崩溃
      return latin1.decode(file.readAsBytesSync(), allowInvalid: true);
    }
  }
}

typedef TrashItem = ({
  File file,
  String dir,
  String slug,
  DateTime time,
  List<int> bytes,
});
