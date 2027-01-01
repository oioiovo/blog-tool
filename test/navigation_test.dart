import 'package:blog_admin/src/deployment.dart';
import 'package:blog_admin/src/outline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('忽略代码围栏，保留重复标题的位置和层级', () {
    const text = '# 一级\r\n~~~md\n## 示例\n~~~\n## 一级\n';
    final result = headings(text);
    expect(result.map((h) => h.level), [1, 2]);
    expect(result.last.offset, text.lastIndexOf('##'));
  });
  const sha = 'abc1234567';
  Map run(String status, String? outcome) => {
    'id': 42,
    'head_sha': sha,
    'head_branch': 'main',
    'event': 'push',
    'status': status,
    'conclusion': outcome,
  };
  test('部署跟踪只采用本次 main 推送，区分成功、取消和失败', () {
    expect(
      deploymentFor('different', [run('completed', 'success')]).done,
      isFalse,
    );
    expect(deploymentFor(sha, [run('completed', 'success')]).success, isTrue);
    expect(deploymentFor(sha, [run('completed', 'failure')]).label, '网站部署失败');
    expect(deploymentFor(sha, [run('completed', 'cancelled')]).label, '部署已取消');
  });
  testWidgets('轮询至部署完成后自动停止', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeploymentBar(
            sha: sha,
            onDismiss: () {},
            lookup: (id) async {
              calls++;
              return deploymentFor(id, [
                calls == 1
                    ? run('in_progress', null)
                    : run('completed', 'success'),
              ]);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('网站部署中'), findsOneWidget);
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(find.textContaining('部署成功'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 2);
  });
  testWidgets('查询限流时不误报网站失败，按指定时间重试', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeploymentBar(
            sha: sha,
            onDismiss: () {},
            lookup: (id) async {
              if (++calls == 1) {
                throw const DeploymentRateLimit(Duration(minutes: 3));
              }
              return deploymentFor(id, [run('completed', 'success')]);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('查询限流'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 1);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.textContaining('部署成功'), findsOneWidget);
  });
}
