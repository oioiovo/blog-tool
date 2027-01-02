import 'dart:io';
import 'package:blog_admin/src/workspace.dart';
import 'package:blog_admin/src/merge_content.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  late String a, b, origin;
  Future<String> git(String dir, List<String> args) async {
    final result = await Process.run('git', args, workingDirectory: dir);
    if (result.exitCode != 0) fail('$args ${result.stderr}');
    return result.stdout.toString().trim();
  }

  Future<Resolution?> defer(Conflict conflict) async => null;
  File file(String root, String name) => File('$root/content/posts/$name.md');
  String post(String body) => '---\ntitle: 测试\n---\n\n$body\n';
  Future<Workspace> openDevice(String device) =>
      Workspace.open(Directory('$device-app'), remote: origin);
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('blog-sync-');
    a = '${tmp.path}/a';
    b = '${tmp.path}/b';
    origin = '${tmp.path}/remote.git';
    await git(tmp.path, ['init', '--bare', '-b', 'main', origin]);
    await git(tmp.path, ['clone', origin, a]);
    Directory('$a/config').createSync();
    File('$a/config/site.json').writeAsStringSync('{}');
    file(a, 'one').parent.createSync(recursive: true);
    file(a, 'one').writeAsStringSync(post('start'));
    await git(a, ['add', '.']);
    await git(a, [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.org',
      'commit',
      '-m',
      'init',
    ]);
    await git(a, ['push', 'origin', 'main']);
    await git(tmp.path, ['clone', origin, b]);
  });
  tearDown(() => tmp.deleteSync(recursive: true));
  test('不兼容 Windows 的图片阻止草稿上传及正式发布，保留本地修改', () async {
    final ws = await openDevice(a);
    final before = await git(origin, ['show-ref']);
    const path = 'public/images/bad?.png';
    final image = File('${ws.repo.root}/$path')..createSync(recursive: true);
    image.writeAsBytesSync([1, 2, 3]);
    await ws.checkpoint();
    final rejected = throwsA(
      isA<SyncProblem>().having((e) => e.message, '错误', contains(path)),
    );
    await expectLater(ws.pushDrafts(defer), rejected);
    await expectLater(ws.publish({path}, await ws.revision), rejected);
    expect(await git(origin, ['show-ref']), before);
    expect(image.readAsBytesSync(), [1, 2, 3]);
  }, skip: Platform.isWindows);

  test('发布按最终快照检查重复 ID 和缺失内链，失败不更新远端', () async {
    final ws = await openDevice(a);
    final old = await git(origin, ['rev-parse', 'main']);
    file(
      ws.repo.root,
      'two',
    ).writeAsStringSync('---\ntitle: 新文\nslug: one\n---\n内容');
    file(
      ws.repo.root,
      'three',
    ).writeAsStringSync(post('[二](/blog/posts/two/)'));
    await ws.checkpoint();
    for (final name in ['two', 'three']) {
      await expectLater(
        ws.publish({'content/posts/$name.md'}, await ws.revision),
        throwsA(
          isA<SyncProblem>().having(
            (e) => e.message,
            '错误',
            contains(name == 'two' ? '重复' : '不存在'),
          ),
        ),
      );
      expect(await git(origin, ['rev-parse', 'main']), old);
    }
    file(ws.repo.root, 'two').writeAsStringSync(post('内容'));
    await ws.checkpoint();
    await ws.publish(ws.changes.toSet(), await ws.revision);
    expect(await git(origin, ['rev-parse', 'main']), isNot(old));
  });

  test('单篇恢复保留其他文章和旧版本，不发布到远端', () async {
    final ws = await openDevice(a);
    const path = 'content/posts/one.md';
    final original = (await ws.postHistory(path)).first.$1;
    final one = file(ws.repo.root, 'one'), two = file(ws.repo.root, 'two');
    one.writeAsStringSync(post('changed'));
    two.writeAsStringSync(post('other'));
    await ws.checkpoint();
    final latest = await ws.revision;
    expect(ws.changes, contains(path));
    await ws.restorePost(path, original);
    expect(one.readAsStringSync(), post('start'));
    expect(two.readAsStringSync(), post('other'));
    expect(ws.changes, isNot(contains(path)));
    expect(await ws.postVersion(path, latest), post('changed'));
    expect(await git(origin, ['rev-parse', 'main']), original);
  });

  test('本地版本、草稿与部分发布不影响开发分支', () async {
    file(a, 'one').writeAsStringSync('开发修改');
    await git(a, ['add', '.']);
    final staged = await git(a, ['write-tree']);
    final first = await openDevice(a);
    final second = await openDevice(b);
    file(first.repo.root, 'one').writeAsStringSync(post('local'));
    file(first.repo.root, '新文章').writeAsStringSync(post('draft'));
    await first.checkpoint();
    expect(
      await git(origin, ['show', 'main:content/posts/one.md']),
      contains('start'),
    );
    await first.pushDrafts(defer);
    await second.sync(defer, includeDrafts: true);
    expect(file(second.repo.root, '新文章').readAsStringSync(), contains('draft'));
    await first.publish({'content/posts/one.md'}, await first.revision);
    expect(first.changes, ['content/posts/新文章.md']);
    expect(
      await git(origin, ['ls-tree', '-r', '--name-only', 'main']),
      isNot(contains('新文章')),
    );
    expect(
      await git(origin, ['show', 'main:content/posts/one.md']),
      contains('local'),
    );
    expect(await git(a, ['write-tree']), staged);
    expect(file(a, 'one').readAsStringSync(), '开发修改');
    expect(await git(a, ['branch', '--show-current']), 'main');
    await second.sync(defer, includeDrafts: true);
    expect(second.changes, ['content/posts/新文章.md']);
  });
  test('冲突暂缓不落盘，手动合并并恢复', () async {
    final x = await openDevice(a), y = await openDevice(b);
    final mine = file(y.repo.root, 'one');
    file(x.repo.root, 'one').writeAsStringSync(post('remote'));
    mine.writeAsStringSync(post('mine'));
    await x.pushDrafts(defer);
    await expectLater(
      y.sync(defer, includeDrafts: true),
      throwsA(isA<PendingConflict>()),
    );
    expect(mine.readAsStringSync(), post('mine'));
    final before = await y.revision;
    await y.pushDrafts((c) async {
      expect(c.remote, post('remote'));
      return (choice: Choice.edit, text: post('merged'));
    });
    expect(mine.readAsStringSync(), post('merged'));
    await y.restore(before);
    expect(mine.readAsStringSync(), post('mine'));
  });
  test('拒绝过期发布并保留离线编辑', () async {
    final x = await openDevice(a), y = await openDevice(b);
    for (final w in [x, y]) {
      file(w.repo.root, 'one').writeAsStringSync(post(w.repo.root));
      await w.checkpoint();
    }
    await x.publish(x.changes.toSet(), await x.revision);
    await expectLater(
      y.publish(y.changes.toSet(), await y.revision),
      throwsA(isA<SyncProblem>()),
    );
    expect(y.changes, isNotEmpty);
    Directory(origin).renameSync('$origin.offline');
    await expectLater(y.sync(defer), throwsA(isA<SyncProblem>()));
    expect(file(y.repo.root, 'one').readAsStringSync(), post(y.repo.root));
  });
  test('两端同名图片保留副本、修改远端文章引用并随文章发布', () async {
    final x = await openDevice(a), y = await openDevice(b);
    for (final ws in [x, y]) {
      ws.repo.saveImage('a.png', [0, 1, ws == x ? 2 : 3]);
      file(
        ws.repo.root,
        ws == x ? 'remote' : 'local',
      ).writeAsStringSync(post('![图](/blog/images/a.png)'));
    }
    await x.pushDrafts(defer);
    await y.sync(
      (c) async => (choice: Choice.both, text: ''),
      includeDrafts: true,
    );
    expect(y.repo.listImages(), hasLength(2));
    expect(
      file(y.repo.root, 'remote').readAsStringSync(),
      contains('a-remote-'),
    );
    expect(file(y.repo.root, 'local').readAsStringSync(), contains('/a.png'));
    final selected = await y.selection({'content/posts/remote.md'});
    expect(selected, hasLength(2));
    await y.publish(selected, await y.revision);
    expect(y.changes, contains('content/posts/local.md'));
    expect(y.changes, contains('public/images/a.png'));
  });

  test('重命名必须成对发布，删除冲突可选择保留', () async {
    final x = await openDevice(a), y = await openDevice(b);
    file(x.repo.root, 'one').renameSync(file(x.repo.root, 'two').path);
    await x.checkpoint();
    final selected = await x.selection({'content/posts/two.md'});
    expect(selected, contains('content/posts/one.md'));
    await x.publish(selected, await x.revision);
    await y.sync(defer);
    expect(file(y.repo.root, 'two').existsSync(), isTrue);
    file(x.repo.root, 'two').deleteSync();
    file(x.repo.root, 'new').writeAsStringSync(post('extra'));
    await x.pushDrafts(defer);
    file(y.repo.root, 'two').writeAsStringSync(post('changed'));
    await y.sync(
      (c) async => (
        choice: c.path.endsWith('two.md') ? Choice.local : Choice.remote,
        text: '',
      ),
      includeDrafts: true,
    );
    expect(file(y.repo.root, 'two').readAsStringSync(), post('changed'));
    expect(file(y.repo.root, 'new').readAsStringSync(), post('extra'));
  });

  test('首次克隆创建普通 workspace 分支，再次启动无需网络并保留编辑', () async {
    final x = await openDevice(a);
    expect(await git(x.repo.root, ['branch', '--show-current']), 'workspace');
    expect(Directory('${x.repo.root}/.git').existsSync(), isTrue);
    expect(x.repo.root, '$a-app${Platform.pathSeparator}repository');
    file(x.repo.root, 'one').writeAsStringSync(post('offline'));
    Directory(origin).renameSync('$origin.offline');
    final next = await openDevice(a);
    await expectLater(next.sync(defer), throwsA(isA<SyncProblem>()));
    expect(file(next.repo.root, 'one').readAsStringSync(), post('offline'));
    expect(next.changes, contains('content/posts/one.md'));
  });

  test('字段级合并', () {
    expect(
      mergeContent('a.json', '{"a":1,"b":2}', '{"a":3,"b":2}', '{"a":1,"b":4}'),
      contains('"b": 4'),
    );
    expect(
      mergeContent(
        'a.md',
        post('a'),
        post('b'),
        post('a').replaceFirst('测试', '改名'),
      ),
      contains('改名'),
    );
  });
}
