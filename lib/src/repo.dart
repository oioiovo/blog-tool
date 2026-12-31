import 'package:flutter/foundation.dart' show listEquals;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'doc.dart';

/// 博客仓库访问层：所有读写都走 dart:io，不依赖本地 HTTP 服务。
class BlogRepo {
  BlogRepo(this.root, {this.drafts});
  final String root;
  final Directory? drafts;
  String get postsPath => p.join(root, 'content', 'posts');
  String get imagesPath => p.join(root, 'public', 'images');
  String get readmePath => p.join(root, 'content', 'README.md');
  String configPath(String name) => p.join(root, 'config', '$name.json');

  // ---------- 仓库定位 ----------

  // macOS 沙盒允许查询目录是否存在，即使没有读取文件的权限。
  // 路径提示只用于文件选择器，启动只使用已恢复授权的目录。
  static Future<BlogRepo?> locate({
    String? authorizedPath,
    bool? requireGrant,
  }) async {
    if (requireGrant ?? Platform.isMacOS) {
      if (authorizedPath == null || !canOpenRepository(authorizedPath)) {
        return null;
      }
      return BlogRepo(authorizedPath);
    }

    final env = Platform.environment['BLOG_REPO'];
    if (env != null && env.isNotEmpty && _looksLikeRepo(env)) {
      return BlogRepo(p.normalize(env));
    }

    if (authorizedPath != null && _looksLikeRepo(authorizedPath)) {
      return BlogRepo(authorizedPath);
    }

    final saved = await _readSavedRoot();
    if (saved != null && _looksLikeRepo(saved)) return BlogRepo(saved);

    final cwd = Directory.current.path;
    final fromCwd = findRoot(cwd);
    if (fromCwd != null) return BlogRepo(fromCwd);

    final exeDir = p.dirname(Platform.resolvedExecutable);
    final fromExe = findRoot(exeDir);
    if (fromExe != null) return BlogRepo(fromExe);

    final sibling = buildRootHint(Platform.resolvedExecutable);
    if (sibling != null && _looksLikeRepo(sibling)) return BlogRepo(sibling);

    return null;
  }

  static bool canOpenRepository(String root) {
    if (!isValidRoot(root)) return false;
    try {
      final git = p.join(root, '.git');
      final head = File(p.join(git, 'HEAD'));
      if (!head.existsSync() || head.readAsStringSync().trim().isEmpty) {
        return false;
      }
      // 验证实际写权限，不触碰索引、分支及用户文件。
      final probe = Directory(git).createTempSync('blog-admin-access-');
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static String? buildRootHint(String executable) {
    final parts = p.split(executable);
    for (var i = parts.length - 3; i > 0; i--) {
      if (parts[i] == 'blog-tool' && parts[i + 1] == 'build') {
        return p.join(p.joinAll(parts.take(i)), 'blog');
      }
    }
    return null;
  }

  static Future<void> remember(String path) async {
    final file = _savedRootFile();
    if (file == null) return;
    try {
      await file.writeAsString(jsonEncode({'repoRoot': path}));
    } catch (_) {
      // 配置写入失败不影响主流程
    }
  }

  static File? _savedRootFile() {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return null;
    return File(p.join(home, '.blog_admin.json'));
  }

  static Future<String?> _readSavedRoot() async {
    final file = _savedRootFile();
    if (file == null || !file.existsSync()) return null;
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map && data['repoRoot'] is String) {
        return data['repoRoot'] as String;
      }
    } catch (_) {
      // 忽略损坏的配置文件
    }
    return null;
  }

  static bool _looksLikeRepo(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return false;
    return Directory(p.join(dir, 'content', 'posts')).existsSync() &&
        Directory(p.join(dir, 'config')).existsSync();
  }

  static bool isValidRoot(String dir) => _looksLikeRepo(dir);

  // Finder 启动时 cwd 通常不在仓库中，Flutter 的 .app 可能嵌套多层。
  static String? findRoot(String start) {
    var dir = p.normalize(start);
    while (true) {
      if (_looksLikeRepo(dir)) return dir;
      final parent = p.dirname(dir);
      if (parent == dir) break;
      dir = parent;
    }
    return null;
  }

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

  String dirPath(String rel) {
    final base = p.normalize(postsPath);
    final target = p.normalize(
      p.joinAll([base, ...rel.split('/').where((s) => s.isNotEmpty)]),
    );
    if (!p.isWithin(base, target) && target != base) {
      throw const FileSystemException('非法的目录路径');
    }
    return target;
  }

  // ---------- 文章树 ----------

  DirNode readTree() {
    final root = DirNode('', '');
    _fill(root, postsPath);
    return root;
  }

  void _fill(DirNode node, String absDir) {
    final dir = Directory(absDir);
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      if (entity is Directory) {
        final child = DirNode(
          name,
          node.path.isEmpty ? name : '${node.path}/$name',
        );
        _fill(child, entity.path);
        node.dirs.add(child);
      } else if (entity is File && name.toLowerCase().endsWith('.md')) {
        final parsed = splitFrontmatter(_readText(entity.path));
        final fileSlug = name.substring(0, name.length - 3);
        final title = parsed.meta['title'];
        node.files.add(
          PostBrief(
            dir: node.path,
            fileSlug: fileSlug,
            title: title == null || title.isEmpty ? fileSlug : title,
            date: parsed.meta['date'] ?? '',
          ),
        );
      }
    }
    node.dirs.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    node.files.sort((a, b) => b.date.compareTo(a.date));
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

  void deletePost(String dir, String fileSlug) {
    final file = File(postFile(dir, fileSlug));
    if (file.existsSync()) file.deleteSync();
  }

  /// 移动文章到另一个目录：只改文件位置，不动 frontmatter 的逻辑分类
  void movePost(String dir, String fileSlug, String targetDir) {
    final doc = readPost(dir, fileSlug);
    doc.dir = targetDir;
    writePost(doc, oldDir: dir, oldSlug: fileSlug);
  }

  void createDir(String rel) {
    if (rel.trim().isEmpty) throw const FileSystemException('目录名不能为空');
    Directory(dirPath(rel)).createSync(recursive: true);
  }

  void renameDir(String oldRel, String newRel) {
    final from = Directory(dirPath(oldRel));
    if (!from.existsSync()) throw const FileSystemException('目录不存在');
    final to = dirPath(newRel);
    Directory(to).parent.createSync(recursive: true);
    from.renameSync(to);
    _rewriteDirField(Directory(to), oldRel, newRel);
  }

  /// 目录改名后，仅更新 dir 字段原本就等于旧路径的文章，
  /// 避免把「逻辑分类」误改成物理路径。
  void _rewriteDirField(Directory dir, String oldRel, String newRel) {
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File || !entity.path.toLowerCase().endsWith('.md')) {
        continue;
      }
      final parsed = splitFrontmatter(_readText(entity.path));
      final current = parsed.meta['dir'];
      if (current == null) continue;
      final suffix = p
          .relative(p.dirname(entity.path), from: dir.path)
          .replaceAll('\\', '/');
      final oldPath = (suffix.isEmpty || suffix == '.')
          ? oldRel
          : '$oldRel/$suffix';
      if (current != oldPath) continue;
      parsed.meta['dir'] = (suffix.isEmpty || suffix == '.')
          ? newRel
          : '$newRel/$suffix';
      entity.writeAsStringSync(buildFrontmatter(parsed.meta, parsed.body));
    }
  }

  void deleteDir(String rel) {
    final dir = Directory(dirPath(rel));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  // ---------- 图片 ----------

  List<String> listImages() {
    final dir = Directory(imagesPath);
    if (!dir.existsSync()) return const [];
    final names =
        dir
            .listSync()
            .whereType<File>()
            .map((f) => p.basename(f.path))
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
    var candidate = p.basename(name);
    for (var i = 1; File(p.join(dir.path, candidate)).existsSync(); i++) {
      if (listEquals(
        File(p.join(dir.path, candidate)).readAsBytesSync(),
        bytes,
      )) {
        return candidate;
      }
      candidate = '${p.basenameWithoutExtension(name)}-$i${p.extension(name)}';
    }
    File(p.join(dir.path, candidate)).writeAsBytesSync(bytes);
    return candidate;
  }

  void deleteImage(String name) {
    final file = File(p.join(imagesPath, p.basename(name)));
    if (file.existsSync()) file.deleteSync();
  }

  /// 把 Markdown 里的图片引用解析成本地绝对路径，网络图片返回 null。
  String? localImagePath(String ref) {
    if (ref.startsWith('http://') ||
        ref.startsWith('https://') ||
        ref.startsWith('data:')) {
      return null;
    }
    var path = ref;
    if (path.startsWith('file://')) {
      try {
        path = Uri.parse(path).toFilePath();
      } catch (_) {
        return null;
      }
    }
    path = path.split('#').first.split('?').first;
    const marker = 'images/';
    final idx = path.indexOf(marker);
    final name = p.basename(
      idx >= 0 ? path.substring(idx + marker.length) : path,
    );
    if (name.isEmpty) return null;
    final candidate = p.join(imagesPath, name);
    return File(candidate).existsSync() ? candidate : null;
  }

  String imageUrl(String name) => '/blog/images/$name';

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
