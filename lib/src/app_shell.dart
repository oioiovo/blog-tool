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
  var _posts = GlobalKey<PostsViewState>();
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
            _posts = GlobalKey<PostsViewState>();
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
    await ws.publish(paths, reviewed);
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: MediaQuery.sizeOf(
                context,
              ).width.clamp(1120.0, double.infinity),
              child: _header(),
            ),
          ),
          if (_error != null && _ws != null)
            Container(
              color: Tone.accent.withValues(alpha: 0.2),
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

  int get _changed => _ws?.changes.length ?? 0;

  Widget _header() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: const BoxDecoration(
        color: Tone.card,
        border: Border(bottom: BorderSide(color: Tone.border)),
      ),
      child: Row(
        children: [
          Tooltip(
            message: widget.repo.root,
            waitDuration: const Duration(milliseconds: 300),
            child: Row(
              children: [
                Image.asset('assets/icon.png', width: 34, height: 34),
                const SizedBox(width: 10),
                Text('个人博客', style: sans(size: 17, weight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(width: 36),
          _tabButton('文章', 0),
          const SizedBox(width: 4),
          _tabButton('站点配置', 1),
          const Spacer(),
          if (widget.account != null) ...[
            TextButton.icon(
              onPressed: _busy ? null : () => _account(manage: true),
              icon: Icon(
                widget.account!.token == null
                    ? Icons.person_outline
                    : Icons.verified_user_outlined,
                size: 17,
              ),
              label: Text(
                widget.account!.token == null ? '连接 GitHub' : 'GitHub 已连接',
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (_ws != null) ...[
            Text(
              _busy ? '处理中…' : _ws!.status,
              style: sans(size: 12, color: Tone.mutedFg),
            ),
            IconButton(
              tooltip: '同步远端',
              onPressed: _busy ? null : () => _run((ws) => ws.sync(_resolve)),
              icon: const Icon(Icons.sync, size: 20),
            ),
            PopupMenuButton<String>(
              enabled: !_busy,
              position: PopupMenuPosition.under,
              tooltip: '草稿与版本',
              onSelected: (value) {
                if (value == 'save') _run(_drafts);
                if (value == 'get') {
                  _run((ws) => ws.sync(_resolve, includeDrafts: true));
                }
                if (value == 'history') _run(_history);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'get', child: Text('拉取远端草稿')),
                PopupMenuItem(value: 'save', child: Text('上传并同步草稿')),
                PopupMenuItem(value: 'history', child: Text('本地版本与恢复')),
              ],
              child: const Padding(
                padding: EdgeInsets.all(10),
                child: Row(
                  children: [
                    Icon(Icons.cloud_outlined, size: 18),
                    SizedBox(width: 6),
                    Text('草稿与版本'),
                    Icon(Icons.expand_more, size: 16),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Text(
            _changed > 0 ? '$_changed 个文件待发布' : '无待发布文件',
            style: sans(
              size: 13,
              color: _changed > 0 ? const Color(0xFF855400) : Tone.mutedFg,
            ),
          ),
          const SizedBox(width: 14),
          FilledButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined, size: 18),
            onPressed: _busy || _ws == null ? null : () => _run(_publish),
            style: FilledButton.styleFrom(
              backgroundColor: _changed > 0 ? Tone.primary : Tone.mutedFg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              minimumSize: Size.zero,
            ),
            label: Text('发布', style: sans(size: 13, color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(String label, int index) {
    final active = _tab == index;
    return InkWell(
      onTap: () => setState(() => _tab = index),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? Tone.selected : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Icon(
              index == 0 ? Icons.article_outlined : Icons.tune,
              size: 18,
              color: active ? Tone.primary : Tone.mutedFg,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: sans(
                size: 14,
                color: active ? Tone.primary : Tone.fg,
                weight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
