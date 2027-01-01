import 'adaptive_header.dart';
import 'deployment.dart';
import 'recovery.dart';
import 'github_account.dart';
import 'workspace.dart';
import 'sync_dialogs.dart';
import 'package:flutter/material.dart';

import 'posts_view.dart';
import 'repo.dart';
import 'site_view.dart';
import 'ui.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.repo, this.workspace, this.account});
  final Workspace? workspace;
  final GitHubAccount? account;

  final BlogRepo repo;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;
  Workspace? _ws;
  bool _busy = false;
  String? _error;
  String? _deployment;
  final _posts = GlobalKey<PostsViewState>();
  var _site = GlobalKey<SiteViewState>();
  bool get _dirty =>
      (_posts.currentState?.dirty ?? false) ||
      (_site.currentState?.dirty ?? false);

  @override
  void initState() {
    super.initState();
    if (widget.workspace != null) {
      _busy = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start();
      });
    }
  }

  Future<void> _start() async {
    try {
      final workspace = widget.workspace!;
      if (!mounted) return;
      _error = null;
      try {
        await workspace.sync(_resolve);
      } finally {
        _ws = workspace;
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (mounted) showToast(context, message);
  }

  Future<Resolution?> _resolve(Conflict conflict) async {
    if (!mounted) return null;
    return resolveConflict(context, conflict);
  }

  Future<void> _run(
    Future<void> Function(Workspace) action, {
    bool reload = true,
  }) async {
    final ws = _ws;
    if (ws == null || _busy) return;
    if (reload && _dirty) {
      _toast('请先保存正在编辑的文章和站点配置');
      return;
    }
    setState(() {
      _busy = true;
      if (reload) _error = null;
    });
    String? before;
    var changed = false;
    try {
      if (reload) before = await ws.revision;
      await action(ws);
    } catch (e) {
      _error = e.toString();
    } finally {
      if (before != null) {
        try {
          changed = before != await ws.revision;
        } catch (e) {
          _error = e.toString();
        }
      }
      if (mounted) {
        setState(() {
          _busy = false;
          if (changed) {
            _posts.currentState?.reload();
            _site = GlobalKey<SiteViewState>();
          }
        });
      }
    }
  }

  void _saveVersion() => _run((ws) => ws.checkpoint(), reload: false);

  Future<bool> _account({bool manage = false}) async {
    final auth = widget.account;
    if (auth == null) return false;
    if (manage || auth.token == null) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => GitHubDialog(account: auth),
      );
      if (!mounted) return false;
      setState(() {});
    }
    return auth.token != null;
  }

  Future<void> _publish(Workspace ws) async {
    await ws.sync(_resolve);
    if (!mounted) return;
    if (ws.changes.isEmpty) {
      _toast('没有待发布内容');
      return;
    }
    final reviewed = await ws.revision;
    if (!mounted) return;
    final chosen = await chooseFiles(context, ws);
    if (chosen == null) return;
    final paths = await ws.selection(chosen);
    if (!mounted ||
        !await confirmDialog(
          context,
          '确认发布以下 ${paths.length} 个文件？包含关联图片与重命名。\n\n${paths.join("\n")}',
          action: '发布到 main',
        )) {
      return;
    }
    if (!await _account()) return;
    _deployment = await ws.publish(paths, reviewed);
    _toast('已推送到 main，网站将由 GitHub Pages 部署');
  }

  Future<void> _drafts(Workspace ws) async {
    await ws.checkpoint();
    if (!mounted) return;
    final list = ws.changes.join('\n');
    if (!await confirmDialog(
      context,
      '将同步并上传所有已保存的文章、图片和配置到 origin/drafts。该分支不触发部署，但公开仓库中的草稿和历史也公开可见。继续吗？\n\n$list',
      action: '上传草稿',
    )) {
      return;
    }
    if (!await _account()) return;
    await ws.pushDrafts(_resolve);
    _toast('草稿已同步到 origin/drafts');
  }

  Future<void> _history(Workspace ws) async {
    final versions = await ws.history();
    if (!mounted) return;
    final version = await chooseVersion(context, versions);
    if (version == null ||
        !mounted ||
        !await confirmDialog(
          context,
          '恢复全部文章、图片和配置到 ${version.substring(0, 8)}？当前内容将保留在本地版本中。',
          action: '恢复版本',
        )) {
      return;
    }
    await ws.restore(version);
  }

  Widget _body() {
    if (_ws == null && (_busy || _error != null)) {
      return Center(
        child: _busy
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SelectableText(_error!),
                  TextButton(
                    onPressed: () {
                      setState(() => _busy = true);
                      _start();
                    },
                    child: const Text('重试'),
                  ),
                ],
              ),
      );
    }
    final repo = _ws?.repo ?? widget.repo;
    return Stack(
      children: [
        AbsorbPointer(
          absorbing: _busy,
          child: ExcludeFocus(
            excluding: _busy,
            child: IndexedStack(
              index: _tab,
              children: [
                PostsView(
                  key: _posts,
                  workspace: _ws,
                  onHistory: _ws == null
                      ? null
                      : (path) => _run((ws) async {
                          final ref = await postVersionDialog(
                            context,
                            ws,
                            path,
                          );
                          if (ref == null || !mounted) return;
                          final posts = _posts.currentState;
                          if (posts == null || !posts.canRestore(path)) {
                            _toast('请先保存此文章或处理自动草稿');
                            return;
                          }
                          await ws.restorePost(path, ref);
                          if (posts.mounted) posts.refreshArticle(path);
                          _toast('文章已恢复到本地');
                        }, reload: false),
                  repo: repo,
                  onToast: _toast,
                  onChanged: _saveVersion,
                ),
                SiteView(
                  key: _site,
                  repo: repo,
                  onToast: _toast,
                  onChanged: _saveVersion,
                ),
              ],
            ),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          AdaptiveHeader(
            root: widget.repo.root,
            tab: _tab,
            onTab: (index) => setState(() => _tab = index),
            busy: _busy,
            status: _ws?.status,
            changed: _ws?.changes.length ?? 0,
            accountLabel: widget.account == null
                ? null
                : widget.account!.token == null
                ? '连接 GitHub'
                : 'GitHub 已连接',
            onAction: _handleAction,
          ),
          if (_deployment case final sha?)
            DeploymentBar(
              key: ValueKey(sha),
              sha: sha,
              lookup: (id) => fetchDeployment(id, token: widget.account?.token),
              onDismiss: () => setState(() => _deployment = null),
            ),
          if (_error != null && _ws != null)
            Container(
              color: context.tone.accent.withValues(alpha: 0.2),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '本地内容已保留 · $_error',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run((ws) => ws.sync(_resolve)),
                    child: const Text('重新同步'),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _error = null),
                    icon: const Icon(Icons.close, size: 17),
                  ),
                ],
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  void _handleAction(HeaderAction action) {
    switch (action) {
      case HeaderAction.account:
        _account(manage: true);
      case HeaderAction.sync:
        _run((ws) => ws.sync(_resolve));
      case HeaderAction.pull:
        _run((ws) => ws.sync(_resolve, includeDrafts: true));
      case HeaderAction.upload:
        _run(_drafts);
      case HeaderAction.history:
        _run(_history);
      case HeaderAction.publish:
        _run(_publish);
    }
  }
}
