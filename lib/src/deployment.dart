import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ui.dart';

const _repo = 'oioiovo/blog';
typedef Deployment = ({String label, bool done, bool success, int? id});

Deployment deploymentFor(String sha, List runs) {
  for (final run in runs.whereType<Map>()) {
    if (run['head_sha'] != sha ||
        run['head_branch'] != 'main' ||
        run['event'] != 'push') {
      continue;
    }
    final done = run['status'] == 'completed';
    final success = run['conclusion'] == 'success';
    final label = done
        ? switch (run['conclusion']) {
            'success' => '网站部署成功',
            'cancelled' => '部署已取消',
            'skipped' => '部署已跳过',
            'timed_out' => '部署超时',
            _ => '网站部署失败',
          }
        : run['status'] == 'in_progress'
        ? '网站部署中'
        : '部署排队中';
    return (label: label, done: done, success: success, id: run['id'] as int?);
  }
  return (label: '等待部署任务', done: false, success: false, id: null);
}

class DeploymentRateLimit implements Exception {
  const DeploymentRateLimit(this.delay);
  final Duration delay;
}

Future<Deployment> fetchDeployment(String sha, {String? token}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final uri = Uri.https(
      'api.github.com',
      '/repos/$_repo/actions/workflows/deploy.yml/runs',
      {'head_sha': sha, 'event': 'push', 'branch': 'main'},
    );
    Future<HttpClientResponse> get(String? credential) async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set('User-Agent', 'oioiovo-blog-tool');
      if (credential != null) {
        request.headers.set('Authorization', 'Bearer $credential');
      }
      return request.close();
    }

    var response = await get(token);
    // Contents 范围的令牌可能没有 Actions 读取权限。
    if (token != null &&
        {401, 403, 404}.contains(response.statusCode) &&
        response.headers.value('x-ratelimit-remaining') != '0' &&
        response.headers.value('retry-after') == null) {
      await response.drain<void>();
      response = await get(null);
    }
    if (response.statusCode == 429 ||
        response.statusCode == 403 &&
            response.headers.value('x-ratelimit-remaining') == '0') {
      final timestamp = int.tryParse(
        response.headers.value('x-ratelimit-reset') ?? '',
      );
      final retry = int.tryParse(response.headers.value('retry-after') ?? '');
      final seconds =
          retry ??
          (timestamp == null
              ? 60
              : timestamp - DateTime.now().millisecondsSinceEpoch ~/ 1000 + 2);
      throw DeploymentRateLimit(Duration(seconds: seconds < 1 ? 60 : seconds));
    }
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final data = jsonDecode(await utf8.decoder.bind(response).join());
    return deploymentFor(sha, data['workflow_runs'] as List);
  } finally {
    client.close(force: true);
  }
}

class DeploymentBar extends StatefulWidget {
  const DeploymentBar({
    super.key,
    required this.sha,
    required this.onDismiss,
    this.lookup = fetchDeployment,
  });
  final String sha;
  final VoidCallback onDismiss;
  final Future<Deployment> Function(String) lookup;
  @override
  State<DeploymentBar> createState() => _DeploymentBarState();
}

class _DeploymentBarState extends State<DeploymentBar> {
  Deployment? result;
  Timer? timer;
  bool loading = false;
  int attempts = 0;
  String? error;
  @override
  void initState() {
    super.initState();
    poll();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    if (loading) return;
    timer?.cancel();
    loading = true;
    attempts++;
    Duration? retry;
    try {
      result = await widget
          .lookup(widget.sha)
          .timeout(const Duration(seconds: 15));
      error = null;
    } on DeploymentRateLimit catch (e) {
      retry = e.delay;
      error = 'GitHub 查询限流，稍后自动重试';
    } catch (_) {
      error = '暂时无法查询部署';
    }
    if (!mounted) return;
    setState(() => loading = false);
    if (result?.done == true) return;
    if (attempts >= 30) {
      error = '自动查询已暂停';
    } else {
      timer = Timer(retry ?? Duration(seconds: error == null ? 15 : 60), poll);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = result?.id;
    final url = Uri.https(
      'github.com',
      id == null
          ? '/$_repo/actions/workflows/deploy.yml'
          : '/$_repo/actions/runs/$id',
    );
    final done = result?.done == true;
    final label = error ?? result?.label ?? '查询部署中';
    return Container(
      height: 36,
      color: context.tone.bg,
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        children: [
          Icon(
            done
                ? (result!.success
                      ? Icons.check_circle_outline
                      : Icons.error_outline)
                : Icons.cloud_outlined,
            size: 16,
            color: done && !result!.success
                ? context.tone.danger
                : context.tone.primary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$label · ${widget.sha.substring(0, 7)}',
              overflow: TextOverflow.ellipsis,
              style: sans(size: 12),
            ),
          ),
          IconButton(
            tooltip: '查看 GitHub Actions',
            icon: const Icon(Icons.open_in_new, size: 16),
            onPressed: () async {
              if (!await launchUrl(url) && context.mounted) {
                showToast(context, '无法打开 GitHub Actions');
              }
            },
          ),
          if (!done)
            IconButton(
              tooltip: '刷新部署状态',
              icon: const Icon(Icons.refresh, size: 16),
              onPressed: loading
                  ? null
                  : () {
                      attempts = 0;
                      poll();
                    },
            ),
          IconButton(
            tooltip: '关闭部署状态',
            icon: const Icon(Icons.close, size: 16),
            onPressed: widget.onDismiss,
          ),
        ],
      ),
    );
  }
}
