import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_executable.dart';
import 'merge_content.dart';
import 'repo.dart';
import 'publish_check.dart';
import 'portable_paths.dart';

const _scope = [
  'content/posts',
  'content/README.md',
  'public/images',
  'config/site.json',
  'config/about.json',
  'config/projects.json',
];
bool _managed(String path) =>
    _scope.contains(path) ||
    path.startsWith('content/posts/') ||
    path.startsWith('public/images/');

class SyncProblem implements Exception {
  SyncProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

class Conflict {
  Conflict(this.path, this.base, this.local, this.remote, this.binary);
  final String path;
  final String? base, local, remote;
  final bool binary;
}

enum Choice { local, remote, edit, both }

typedef Resolution = ({Choice choice, String text});
typedef Resolver = Future<Resolution?> Function(Conflict conflict);

const blogRemote = 'https://github.com/oioiovo/blog.git';

class _Git {
  _Git(this.root, {this.token});
  final String? Function()? token;
  final String root;
  Future<String> run(
    List<String> args, {
    String? index,
    List<int> accept = const [0],
    bool raw = false,
  }) async {
    final executable = await gitExecutable;
    final authPush = args.first == 'push' && token != null;
    String? header;
    if (authPush) {
      if (await run(['remote', 'get-url', '--push', '--all', 'origin']) !=
          blogRemote) {
        throw SyncProblem('远端地址与博客不符，已阻止上传');
      }
      final secret = token!();
      if (secret == null || secret.isEmpty) throw SyncProblem('请先连接 GitHub');
      header =
          'Authorization: Basic ${base64Encode(utf8.encode("x-access-token:$secret"))}';
    }
    final process = await Process.start(
      executable,
      [
        '--literal-pathspecs',
        '-c',
        'core.quotepath=false',
        '-c',
        'credential.helper=',
        '-c',
        'http.followRedirects=false',
        if (header != null)
          '--config-env=http.$blogRemote.extraHeader=BLOG_GIT_HEADER',
        ...args,
      ],
      workingDirectory: root,
      environment: {
        ...gitEnvironment(executable),
        'GIT_CONFIG_NOSYSTEM': '1',
        'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
        'GIT_TRACE': '0',
        'GIT_TRACE_CURL': '0',
        'GIT_CURL_VERBOSE': '0',
        'BLOG_GIT_HEADER': ?header,
        'GIT_TERMINAL_PROMPT': '0',
        'GIT_MERGE_AUTOEDIT': 'no',
        'GIT_INDEX_FILE': ?index,
      },
    );
    final output = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final errors = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    unawaited(process.stdin.close());
    final code = await process.exitCode.timeout(
      Duration(seconds: args.first == 'clone' ? 180 : 45),
      onTimeout: () {
        process.kill();
        throw SyncProblem('Git 操作超时，请检查网络和凭据');
      },
    );
    final out = await output;
    final err = await errors;
    if (!accept.contains(code)) {
      if (authPush) {
        if (RegExp(
          '403|401|authentication failed|permission .* denied',
          caseSensitive: false,
        ).hasMatch(err)) {
          throw SyncProblem('GitHub 拒绝推送，请检查令牌有效期和博客内容写入权限');
        }
        throw SyncProblem('推送未完成，请检查网络、分支权限或远端更新，重新同步后重试');
      }
      final reason = err
          .trim()
          .split('\n')
          .last
          .replaceAll(RegExp(r'https?://[^/\s]+@'), 'https://');
      throw SyncProblem(
        reason.isEmpty ? 'Git ${args.first} 失败（$code）' : reason,
      );
    }
    return raw ? out : out.trimRight();
  }

  Future<String> ref(String name) =>
      run(['rev-parse', '--verify', '--quiet', name], accept: [0, 1]);
}

class Workspace {
  Workspace._(this._git, this.data);
  final _Git _git;
  final Directory data;
  static const _branch = 'workspace';
  static const _main = 'refs/remotes/origin/main';
  static const _draft = 'refs/remotes/origin/drafts';
  late final repo = BlogRepo(
    _git.root,
    drafts: Directory(p.join(data.path, 'drafts')),
  );
  String? pendingConflict;
  String status = '本地模式';
  List<String> changes = [];
  bool get usesDrafts => File(p.join(data.path, 'sync-drafts')).existsSync();

  // 首次初始化在临时目录完成。中断或网络失败不会留下半个可用仓库。
  static Future<Workspace> open(
    Directory data, {
    String remote = blogRemote,
    String? Function()? token,
  }) async {
    await data.create(recursive: true);
    final dir = Directory(p.join(data.path, 'repository'));
    if (!await dir.exists()) {
      final tmp = await data.createTemp('clone-');
      try {
        final git = _Git(tmp.path);
        await git.run([
          'clone',
          '--no-tags',
          '--branch',
          'main',
          '--',
          remote,
          '.',
        ]);
        await git.run(['switch', '--no-track', '-c', _branch, 'origin/main']);
        if (!BlogRepo.isValidRoot(tmp.path)) {
          throw SyncProblem('远端仓库缺少博客内容或配置');
        }
        await Workspace._(git, data)._checkLinks('HEAD');
        await tmp.rename(dir.path);
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    }
    if (!Directory(p.join(dir.path, '.git')).existsSync()) {
      throw SyncProblem('应用仓库不完整，已保留原目录：${dir.path}');
    }
    final git = _Git(
      dir.path,
      token: remote == blogRemote ? (token ?? () => null) : null,
    );
    if (await git.run(['remote', 'get-url', 'origin']) != remote) {
      throw SyncProblem('应用仓库来源不匹配，已暂停同步');
    }
    final ws = Workspace._(git, data);
    await ws._check();
    await ws._checkLinks('HEAD');
    if (!BlogRepo.isValidRoot(dir.path)) throw SyncProblem('工作分支缺少博客内容或配置');
    return ws;
  }

  Future<void> _check() async {
    if (await _git.run(['branch', '--show-current']) != _branch) {
      throw SyncProblem('应用仓库分支已切换，暂停写入');
    }
    if ((await _git.run(['ls-files', '-u'])).isNotEmpty ||
        (await _git.ref('MERGE_HEAD')).isNotEmpty) {
      throw SyncProblem('本地仓库有未完成的合并，请先处理');
    }
  }

  Future<List<String>> _files(List<String> args) async => (await _git.run(
    args,
    raw: true,
  )).split('\x00').where((v) => v.isNotEmpty).toList();

  String describe(String name) =>
      File(p.join(repo.root, name)).existsSync() ? '新增或修改' : '删除';
  Future<void> refresh() async {
    if ((await _git.ref(_main)).isEmpty) {
      changes = [];
      return;
    }
    final baseline = await _git.run(["merge-base", _main, "HEAD"]);
    changes = await _files([
      'diff',
      '--name-only',
      '--no-renames',
      '-z',
      baseline,
      'HEAD',
      '--',
      ..._scope,
    ]);
  }

  Future<void> checkpoint() async {
    await _check();
    final changed = await _files([
      'ls-files',
      '--modified',
      '--others',
      '--deleted',
      '--exclude-standard',
      '-z',
      '--',
      ..._scope,
    ]);
    if ((await _git.run(['diff', '--cached', '--name-only'])).isNotEmpty) {
      throw SyncProblem('应用仓库已有暂存内容，请检查后重试');
    }
    if (changed.isNotEmpty) {
      final files = changed.toSet().toList();
      await _git.run(['add', '-A', '--', ...files]);
      if ((await _git.run(['diff', '--cached', '--name-only'])).isNotEmpty) {
        final tree = await _git.run(['write-tree']);
        final old = await _git.ref('HEAD');
        final next = await _commit(tree, [
          old,
        ], '保存：${files.first} 等 ${files.length} 个文件');
        await _git.run(['update-ref', '-m', '保存博客内容', 'HEAD', next, old]);
      }
    }
    await refresh();
  }

  Future<String> _commit(
    String tree,
    List<String> parents,
    String message,
  ) async {
    final identity = await _git.run(
      ['config', '--get', 'user.email'],
      accept: [0, 1],
    );
    return _git.run([
      if (identity.isEmpty) ...[
        '-c',
        'user.name=Blog Admin',
        '-c',
        'user.email=blog-admin@localhost',
      ],
      'commit-tree',
      tree,
      for (final parent in parents.toSet()) ...['-p', parent],
      '-m',
      message,
    ]);
  }

  Future<T> _index<T>(
    String tree,
    Future<T> Function(String index) action,
  ) async {
    final temp = await data.createTemp('index-');
    final index = p.join(temp.path, 'index');
    try {
      await _git.run(['read-tree', tree], index: index);
      return await action(index);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<void> _checkLinks(String commit) async {
    final links = await _git.run(['ls-tree', '-r', commit, '--', ..._scope]);
    if (RegExp(r'^(120000|160000) ', multiLine: true).hasMatch(links)) {
      throw SyncProblem('检测到链接或子模块，暂停更新博客目录');
    }
  }

  Future<void> _advance(String commit) async {
    await _checkLinks(commit);
    await _git.run(['merge', '--ff-only', '--no-edit', commit]);
  }

  Future<void> sync(Resolver resolve, {bool includeDrafts = false}) async {
    await checkpoint();
    status = '正在同步';
    try {
      await _git.run([
        'fetch',
        '--no-tags',
        'origin',
        'refs/heads/main:$_main',
      ]);
      await _merge(await _git.ref(_main), resolve, main: true);
      if (includeDrafts) {
        File(p.join(data.path, 'sync-drafts')).writeAsStringSync('enabled');
      }
      if (includeDrafts || usesDrafts) {
        final exists = await _git.run([
          'ls-remote',
          '--heads',
          'origin',
          'refs/heads/drafts',
        ]);
        if (exists.isNotEmpty) {
          await _git.run([
            'fetch',
            '--no-tags',
            'origin',
            'refs/heads/drafts:$_draft',
          ]);
          await _merge(await _git.ref(_draft), resolve, main: false);
        }
      }
      pendingConflict = null;
      status = '已同步';
    } catch (e) {
      if (e is PendingConflict) pendingConflict = e.path;
      status = e is PendingConflict ? '冲突待处理' : '未同步';
      rethrow;
    } finally {
      await refresh();
    }
  }

  Future<void> _merge(
    String target,
    Resolver resolve, {
    required bool main,
  }) async {
    final local = await _git.ref('HEAD');
    final base = await _git.run(['merge-base', local, target]);
    if (base == target) return;
    if (!main) {
      final common = await _git.run(['merge-base', _main, target]);
      final files = await _files([
        'diff',
        '--name-only',
        '--no-renames',
        '-z',
        common,
        target,
      ]);
      if (files.any((name) => !_managed(name))) {
        throw SyncProblem('草稿分支包含非博客内容，请检查远端');
      }
    }
    if (base == local) {
      await _advance(target);
      return;
    }
    final result = (await _git.run(
      ['merge-tree', '--write-tree', '--name-only', '-z', local, target],
      accept: [0, 1],
      raw: true,
    )).split('\x00');
    var tree = result.first;
    final conflicts = result
        .skip(1)
        .takeWhile((name) => name.isNotEmpty)
        .toSet();
    // Git 可能把删除和另一篇相似的新文章识别为改名。对端改过原文件时，
    // 同时展示两个路径，避免把编辑内容静默移到另一篇文章。
    for (final (side, other) in [(target, local), (local, target)]) {
      for (final pair in await _renames(base, side)) {
        final original = pair.first;
        final otherId = await _git.ref('$other:$original');
        if (otherId != await _git.ref('$base:$original') &&
            (otherId.isNotEmpty ||
                await _git.ref('$other:${pair.last}') == '')) {
          conflicts.addAll(pair);
        }
      }
    }
    if (conflicts.isNotEmpty) {
      tree = await _index(tree, (index) async {
        final copies = <String, String>{};
        for (final path in conflicts) {
          if (!_managed(path)) throw SyncProblem('源码合并冲突，请在 Git 工具中处理：$path');
          final binary = path.startsWith('public/images/');
          Future<String?> read(String ref) async {
            final oid = await _git.ref('$ref:$path');
            if (oid.isEmpty) return null;
            return binary
                ? oid
                : await _git.run(['cat-file', 'blob', oid], raw: true);
          }

          final file = Conflict(
            path,
            await read(base),
            await read(local),
            await read(target),
            binary,
          );
          final auto = binary
              ? null
              : mergeContent(path, file.base, file.local, file.remote);
          final answer = auto == null
              ? await resolve(file)
              : (choice: Choice.edit, text: auto);
          if (answer == null) throw PendingConflict(path);
          if (answer.choice == Choice.edit) {
            if (binary) throw SyncProblem('图片不能作为文本编辑');
            if (path.endsWith('.json')) jsonDecode(answer.text);
            final temp = File('$index.content')..writeAsStringSync(answer.text);
            final blob = await _git.run(['hash-object', '-w', temp.path]);
            await _git.run([
              'update-index',
              '--add',
              '--cacheinfo',
              '100644',
              blob,
              path,
            ], index: index);
          } else {
            if (answer.choice == Choice.both) {
              if (!binary || file.local == null || file.remote == null) {
                throw SyncProblem('该文件无法保留两个版本');
              }
              final copy =
                  '${p.posix.withoutExtension(path)}-remote-${file.remote!.substring(0, 8)}${p.posix.extension(path)}';
              if ((await _git.ref('$tree:$copy')).isNotEmpty) {
                throw SyncProblem('副本已存在：$copy');
              }
              copies[path] = copy;
              await _git.run([
                'update-index',
                '--add',
                '--cacheinfo',
                '100644',
                file.remote!,
                copy,
              ], index: index);
            }
            final source = answer.choice == Choice.remote ? target : local;
            if ((await _git.ref('$source:$path')).isEmpty) {
              await _git.run([
                'update-index',
                '--force-remove',
                '--',
                path,
              ], index: index);
              continue;
            }
            await _git.run([
              'restore',
              '--source=$source',
              '--staged',
              '--',
              path,
            ], index: index);
          }
        }
        if (copies.isNotEmpty) {
          // 只改写完全来自远端的文章。手工合并或双方修改过的文章保留原图引用。
          final merged = await _git.run(['write-tree'], index: index);
          final paths = await _files([
            'diff',
            '-z',
            '--name-only',
            local,
            merged,
            '--',
            'content',
          ]);
          for (final path in paths.where((v) => v.endsWith('.md'))) {
            final oid = await _git.ref('$merged:$path');
            if (oid.isEmpty || oid != await _git.ref('$target:$path')) continue;
            final original = await _git.run([
              'cat-file',
              'blob',
              oid,
            ], raw: true);
            var updated = original;
            for (final pair in copies.entries) {
              updated = updated
                  .replaceAll(
                    '(${pair.key.substring(6)})',
                    '(${pair.value.substring(6)})',
                  )
                  .replaceAll(
                    '(/blog${pair.key.substring(6)})',
                    '(/blog${pair.value.substring(6)})',
                  );
            }
            if (updated == original) continue;
            final temp = File('$index.content')..writeAsStringSync(updated);
            final blob = await _git.run(['hash-object', '-w', temp.path]);
            await _git.run([
              'update-index',
              '--add',
              '--cacheinfo',
              '100644',
              blob,
              path,
            ], index: index);
          }
        }
        return _git.run(['write-tree'], index: index);
      });
    }
    final merged = await _commit(tree, [
      local,
      target,
    ], main ? '同步正式版本' : '合并远端草稿');
    await _advance(merged);
  }

  // 临时索引从正式版本开始，只有勾选的路径进入发布树。
  Future<String> _selectedTree(String base, Iterable<String> files) async {
    return _index(base, (index) async {
      await _git.run([
        'restore',
        '--staged',
        '--source=HEAD',
        '--',
        ...files,
      ], index: index);
      if ((await _git.run([
            'ls-files',
            '--stage',
            '--',
            ...files,
          ], index: index))
          .split('\n')
          .any((v) => v.startsWith('120000 ') || v.startsWith('160000 '))) {
        throw SyncProblem('不支持同步符号链接或子模块');
      }
      return _git.run(['write-tree'], index: index);
    });
  }

  Future<void> _link(String head, String remote) async {
    if (await _git.ref('HEAD') != head) {
      throw SyncProblem('推送完成，但本地仓库已变化，请重新同步');
    }
    final commit = await _commit(await _git.ref('HEAD^{tree}'), [
      head,
      remote,
    ], '记录远端同步点');
    await _advance(commit);
    await refresh();
  }

  Future<void> pushDrafts(Resolver resolve) async {
    await sync(resolve, includeDrafts: true);
    final base = await _git.ref(_main);
    final head = await _git.ref('HEAD');
    final existing = await _git.run([
      'ls-remote',
      '--heads',
      'origin',
      'refs/heads/drafts',
    ]);
    final previous = existing.isEmpty ? '' : existing.split('\t').first;
    if (await _git.run(['merge-base', base, head]) != base) {
      throw SyncProblem('正式分支有变动，请重新同步');
    }
    if (previous.isNotEmpty &&
        (previous != await _git.ref(_draft) ||
            await _git.run(['merge-base', previous, head]) != previous)) {
      throw SyncProblem('远端草稿已变化，请重新同步');
    }
    final tree = changes.isEmpty
        ? await _git.ref('$base^{tree}')
        : await _selectedTree(base, changes);
    if (previous.isEmpty && changes.isEmpty) throw SyncProblem('没有可上传的草稿');
    if (previous.isEmpty || tree != await _git.ref('$previous^{tree}')) {
      await _portableFiles(tree);
      final next = await _commit(tree, [
        if (previous.isNotEmpty) previous,
        base,
      ], '同步博客草稿');
      status = '草稿上传未完成';
      await _git.run(['push', 'origin', '$next:refs/heads/drafts']);
      await _link(head, next);
    }

    status = '草稿已同步';
  }

  Future<List<List<String>>> renames() => _renames(_main, 'HEAD');
  Future<List<List<String>>> _renames(String from, String to) async {
    final parts = await _files([
      'diff',
      '--name-status',
      '-M',
      '-z',
      from,
      to,
      '--',
      ..._scope,
    ]);
    final pairs = <List<String>>[];
    for (var i = 0; i < parts.length;) {
      final op = parts[i++];
      final path = parts[i++];
      if (op.startsWith('R')) pairs.add([path, parts[i++]]);
    }
    return pairs;
  }

  static final _imageRefs = RegExp(
    r'!\[[^\]]*\]\((?:/blog)?(/images/[^)\s?#]+)',
  );
  Future<Set<String>> selection(Set<String> selected) async {
    final paths = {...selected};
    for (final pair in await renames()) {
      if (pair.any(paths.contains)) paths.addAll(pair);
    }
    for (final name in paths.toList()) {
      if (!name.endsWith('.md')) continue;
      final file = File(p.join(repo.root, name));
      if (!file.existsSync()) continue;
      final text = file.readAsStringSync();
      for (final match in _imageRefs.allMatches(text)) {
        final image = 'public${Uri.decodeComponent(match[1]!)}';
        if (changes.contains(image)) paths.add(image);
      }
    }
    return paths;
  }

  Future<String> publish(Set<String> selected, String reviewed) async {
    await checkpoint();
    final base = await _git.ref(_main);
    final head = await _git.ref('HEAD');
    if (reviewed != head ||
        selected.isEmpty ||
        !changes.toSet().containsAll(selected)) {
      throw SyncProblem('内容已变化，请重新选择');
    }
    if ((await _git.run(['merge-base', base, head])) != base) {
      throw SyncProblem('请先同步远端版本');
    }
    final paths = await selection(selected);
    if (!selected.containsAll(paths)) throw SyncProblem('请确认关联图片和重命名文件');
    final tree = await _selectedTree(base, paths);
    await _validate(tree, paths);
    final commit = await _commit(tree, [
      base,
    ], 'docs: 发布 ${paths.length} 个博客文件');
    status = '发布未完成';
    await _git.run(['push', 'origin', '$commit:refs/heads/main']);
    await _link(head, commit);
    status = '已推送 main';
    return commit;
  }

  Future<String> get revision => _git.ref('HEAD');

  Future<List<String>> _portableFiles(String tree) async {
    final names = await _files([
      'ls-tree',
      '-r',
      '--name-only',
      '-z',
      tree,
      '--',
      ..._scope,
    ]);
    try {
      checkPortablePaths(names);
    } on FormatException catch (e) {
      throw SyncProblem(e.message);
    }
    return names;
  }

  Future<void> _validate(String tree, Set<String> paths) async {
    final names = await _portableFiles(tree);
    final checks = PublishCheck();
    for (final name in names) {
      if (name.endsWith('.json') && paths.contains(name)) {
        final value = jsonDecode(await _git.run(['show', '$tree:$name']));
        if (name == 'config/projects.json' ? value is! List : value is! Map) {
          throw SyncProblem('配置格式错误：$name');
        }
      }
      if (!name.endsWith('.md')) continue;
      final text = await _git.run(['show', '$tree:$name']);
      try {
        checks.add(name, text);
      } on FormatException catch (e) {
        throw SyncProblem('$name：${e.message}');
      }
      if (RegExp(r'^<{7} |^>{7} ', multiLine: true).hasMatch(text)) {
        throw SyncProblem('仍有冲突标记：$name');
      }
    }
    try {
      checks.verify(names.toSet());
    } on FormatException catch (e) {
      throw SyncProblem(e.message);
    }
  }

  Future<List<(String, String)>> postHistory(String path) async {
    final raw = await _git.run([
      'log',
      '--first-parent',
      '--diff-filter=AM',
      '-50',
      '--date=format-local:%Y-%m-%d %H:%M',
      '--format=%H %ad · %s',
      '--',
      path,
    ]);
    return [
      for (final line in raw.split('\n'))
        if (line.contains(' '))
          (line.split(' ').first, line.substring(line.indexOf(' ') + 1)),
    ];
  }

  Future<String> postVersion(String path, String ref) {
    if (!path.startsWith('content/posts/') ||
        !path.endsWith('.md') ||
        path.split('/').contains('..') ||
        !RegExp(r'^[0-9a-f]{40,64}$').hasMatch(ref)) {
      throw SyncProblem('文章路径或版本无效');
    }
    return _git.run(['show', '$ref:$path'], raw: true);
  }

  Future<void> restorePost(String path, String ref) async {
    final raw = await postVersion(path, ref);
    await checkpoint();
    final file = File(p.join(repo.root, path));
    if (!file.existsSync()) throw SyncProblem('文章已删除，请从回收站恢复');
    final temp = File(p.join(data.path, 'restore-post.tmp'));
    temp.writeAsStringSync(raw, flush: true);
    temp.renameSync(file.path);
    await checkpoint();
  }

  Future<List<(String, String)>> history() async {
    final lines = await _git.run([
      'log',
      '--first-parent',
      '-30',
      '--format=%H %as %s',
      '--',
      ..._scope,
    ]);
    return lines
        .split('\n')
        .where((line) => line.contains(' '))
        .map(
          (line) =>
              (line.split(' ').first, line.substring(line.indexOf(' ') + 1)),
        )
        .toList();
  }

  Future<void> restore(String revision) async {
    await checkpoint();
    final changed = await _files([
      'diff',
      '--name-only',
      '-z',
      '--no-renames',
      'HEAD',
      revision,
      '--',
      ..._scope,
    ]);
    if (changed.isEmpty) return;
    final tree = await _index('HEAD', (index) async {
      await _git.run([
        'restore',
        '--staged',
        '--source=$revision',
        '--',
        ...changed,
      ], index: index);
      return _git.run(['write-tree'], index: index);
    });
    final next = await _commit(tree, [
      await _git.ref('HEAD'),
    ], '恢复内容至 ${revision.substring(0, 8)}');
    await _advance(next);
    await refresh();
  }
}

class PendingConflict extends SyncProblem {
  final String path;
  PendingConflict(this.path) : super('冲突待处理：$path。再次同步可继续处理');
}
