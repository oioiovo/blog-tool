import 'package:flutter/material.dart';
import 'dart:io';
import 'package:blog_admin/src/github_account.dart';
import 'package:blog_admin/src/workspace.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('失败的克隆不会污染应用数据目录', () async {
    final dir = Directory.systemTemp.createTempSync('blog-admin-data-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final draft = File(p.join(dir.path, 'keep'))..writeAsStringSync('draft');
    await expectLater(
      Workspace.open(dir, remote: p.join(dir.path, 'missing.git')),
      throwsA(isA<SyncProblem>()),
    );
    expect(dir.listSync().map((e) => e.path), [draft.path]);
    expect(draft.readAsStringSync(), 'draft');
  });
  test('拒绝用其他目录覆盖损坏的本地仓库', () async {
    final dir = Directory.systemTemp.createTempSync('blog-admin-recovery-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cached = Directory(p.join(dir.path, 'repository'))..createSync();
    final doc = File(p.join(cached.path, 'draft'))..writeAsStringSync('keep');
    await expectLater(Workspace.open(dir), throwsA(isA<SyncProblem>()));
    expect(doc.readAsStringSync(), 'keep');
  });
  test('模拟授权、重启恢复、撤销和拒绝无效令牌', () async {
    final account = GitHubAccount(validate: (token) async => 'demo');
    await expectLater(account.connect('bad'), throwsFormatException);
    await account.connect('github_pat_TEST_ONLY');
    final next = GitHubAccount();
    await next.restore();
    expect(next.login, 'demo');
    expect(next.token, account.token);
    await next.disconnect();
    final fresh = GitHubAccount();
    await fresh.restore();
    expect(fresh.token, isNull);
  });
  test('验证失败不保存凭据', () async {
    final account = GitHubAccount(
      validate: (_) async => throw const FormatException(),
    );
    await expectLater(
      account.connect('github_pat_INVALID'),
      throwsFormatException,
    );
    await account.restore();
    expect(account.login, isNull);
  });

  testWidgets('授权窗口隐藏令牌，验证并保存后可断开连接', (tester) async {
    final auth = GitHubAccount(validate: (token) async => 'demo');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => GitHubDialog(account: auth),
              ),
              child: const Text('授权测试'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('授权测试'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), 'github_pat_MOCK_TOKEN');
    await tester.tap(find.text('验证并保存'));
    await tester.pumpAndSettle();
    expect(auth.login, 'demo');
    expect(find.byType(GitHubDialog), findsNothing);
    await tester.tap(find.text('授权测试'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub · @demo'), findsOneWidget);
    await tester.tap(find.text('断开连接'));
    await tester.pumpAndSettle();
    expect(auth.token, isNull);
    expect(find.byType(GitHubDialog), findsNothing);
  });
}
