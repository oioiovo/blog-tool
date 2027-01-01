import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'doc.dart';
import 'directory_picker.dart';
import 'new_post_dialog.dart';
import 'editor_view.dart';
import 'repo.dart';
import 'workspace.dart';
import 'recovery.dart';
import 'ui.dart';

class _DragData {
  _DragData.post(this.dir, this.slug, this.category) : isDir = false, path = '';

  final String category;
  _DragData.dir(this.path) : category = "", isDir = true, dir = '', slug = '';

  final bool isDir;
  final String dir;
  final String slug;
  final String path;
}

enum _CtxKind { dir, file }

class _Ctx {
  _Ctx(this.kind, this.path, this.slug);

  final _CtxKind kind;
  final String path;
  final String slug;
}

class PostsView extends StatefulWidget {
  const PostsView({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onChanged,
    this.workspace,
    this.onHistory,
  });

  final Workspace? workspace;
  final ValueChanged<String>? onHistory;
  final BlogRepo repo;
  final ValueChanged<String> onToast;

  /// 内容发生变化（保存/删除/移动），用于刷新 git 状态
  final VoidCallback onChanged;

  @override
  State<PostsView> createState() => PostsViewState();
}

class _OpenPost {
  _OpenPost(this.doc, this.readme);
  PostDoc doc;
  final bool readme;
  final key = GlobalKey<EditorViewState>();
  final anchor = GlobalKey();
  String get path =>
      readme ? 'content/README.md' : _postPath(doc.dir, doc.fileSlug);
  bool get dirty => key.currentState?.dirty ?? false;
  bool get pending => key.currentState?.pendingRecovery ?? false;
}

String _postPath(String dir, String slug) =>
    ['content/posts', if (dir.isNotEmpty) dir, '$slug.md'].join('/');

class PostsViewState extends State<PostsView> {
  final _tabs = <String, _OpenPost>{};
  _OpenPost? _active;
  PostDoc? get _doc => _active?.doc;
  bool get _readme => _active?.readme ?? false;

  void _activate(_OpenPost tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    _active = _tabs.putIfAbsent(tab.path, () => tab);
    _drawerOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _active?.anchor.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(target, alignment: 0.5);
      }
    });
  }

  final _draftPaths = <String>{};
  void _removeTab(String path) {
    final removed = _tabs.remove(path);
    if (removed != null && (removed.dirty || removed.pending)) {
      _draftPaths.add(path);
    }
    if (removed == _active) {
      _active = _tabs.values.lastOrNull;
      if (_active != null) _activate(_active!);
    }
  }

  Future<void> _close(_OpenPost tab) async {
    if (tab.dirty) {
      if (!await confirmDialog(
            context,
            '《${tab.readme ? "README" : tab.doc.title}》尚未保存，关闭后保留本机自动草稿？',
            action: '保留草稿并关闭',
          ) ||
          !mounted) {
        return;
      }
      if (!(tab.key.currentState?.saveDraftForClose() ?? false)) return;
    }
    setState(() => _removeTab(tab.path));
  }

  bool canRestore(String path) {
    final tab = _tabs[path];
    return tab == null || (!tab.dirty && !tab.pending);
  }

  void refreshArticle(String path) {
    final tab = _tabs[path];
    setState(() {
      if (tab != null) {
        final replacement = _OpenPost(
          widget.repo.readPost(tab.doc.dir, tab.doc.fileSlug),
          false,
        );
        _tabs[path] = replacement;
        if (_active == tab) _active = replacement;
        _expandPath(replacement.doc.category);
      }
      _load();
    });
  }

  void reload() {
    final current = _active?.path;
    setState(() {
      _load();
      final paths = {
        for (final folder in _tree.allDirs)
          for (final f in folder.files) _postPath(f.dir, f.fileSlug),
      };
      for (final tab in _tabs.values.toList()) {
        if (tab.readme) {
          tab.doc.content = widget.repo.readReadme();
          _tabs[tab.path] = _OpenPost(tab.doc, true);
        } else if (paths.contains(tab.path)) {
          _tabs[tab.path] = _OpenPost(
            widget.repo.readPost(tab.doc.dir, tab.doc.fileSlug),
            false,
          );
        } else {
          _tabs.remove(tab.path);
        }
      }
      _active = _tabs[current] ?? _tabs.values.lastOrNull;
    });
  }

  Future<void> _trash() async {
    try {
      if (await openBin(context, widget.repo) && mounted) {
        _refresh();
        widget.onChanged();
        widget.onToast('已恢复到原目录');
      }
    } catch (e) {
      widget.onToast('回收站读取失败：$e');
    }
  }

  bool _collapsed = false;
  bool _drawerOpen = false;

  bool _imagesOpen = false;
  String _query = '';
  final _search = TextEditingController();
  final _focus = FocusNode();
  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get dirty => _tabs.values.any((tab) => tab.dirty);
  void _toggle(bool overlay) => setState(() {
    if (overlay) {
      _drawerOpen = !_drawerOpen;
    } else {
      _collapsed = !_collapsed;
    }
  });

  DirNode _tree = DirNode('', '');
  final Set<String> _expanded = <String>{};
  bool _didInitialExpand = false;
  List<String> _images = const <String>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final tree = widget.repo.readTree();
    _tree = tree;
    _draftPaths.clear();
    for (final dir in tree.allDirs) {
      for (final file in dir.files) {
        if (widget.repo
                .draftFile('${file.dir}/${file.fileSlug}')
                ?.existsSync() ??
            false) {
          _draftPaths.add(_postPath(file.dir, file.fileSlug));
        }
      }
    }
    if (!_didInitialExpand) {
      for (final dir in tree.allDirs) {
        if (dir.path.isNotEmpty) _expanded.add(dir.path);
      }
      _didInitialExpand = true;
    }
    _images = widget.repo.listImages();
  }

  void _refresh() => setState(_load);

  // ---------- 打开 ----------

  void _openPost(PostBrief brief) {
    try {
      final doc = widget.repo.readPost(brief.dir, brief.fileSlug);
      setState(() {
        _drawerOpen = false;
        _activate(_OpenPost(doc, false));
      });
    } catch (e) {
      widget.onToast('打开失败：$e');
    }
  }

  void _openReadme() {
    setState(() {
      _drawerOpen = false;
      _activate(
        _OpenPost(
          PostDoc(
            dir: '',
            fileSlug: 'README',
            meta: {},
            content: widget.repo.readReadme(),
          ),
          true,
        ),
      );
    });
  }

  // ---------- 文章/目录操作 ----------

  Future<void> _createPost(String dir) async {
    final result = await showDialog<NewPost>(
      context: context,
      builder: (_) =>
          NewPostDialog(tree: widget.repo.readTree(), initialDir: dir),
    );
    if (!mounted || result == null) return;
    try {
      final slug = widget.repo.newPostId();
      final doc = PostDoc(
        dir: '',
        fileSlug: slug,
        meta: {'slug': slug},
        content: '',
      );
      doc.applyMeta(
        title: result.title,
        summary: '',
        date: todayIso(),
        tags: const [],
        dir: result.category,
      );
      widget.repo.writePost(doc);
      _expandPath(result.category);
      setState(() {
        _drawerOpen = false;
        _activate(_OpenPost(doc, false));
      });
      _refresh();
      widget.onChanged();
      widget.onToast('已创建《${result.title}》');
    } catch (e) {
      widget.onToast('创建失败：$e');
    }
  }

  Future<void> _createDir(String parent) async {
    final input = await promptText(
      context,
      title: '新建目录',
      initial: parent.isEmpty ? '' : '$parent/',
      hint: '例如 frontend/vue',
    );
    if (!mounted || input == null) return;
    final rel = input
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    if (rel.isEmpty) return;
    try {
      widget.repo.createDir(rel);
      final parentPath = rel.contains('/')
          ? rel.substring(0, rel.lastIndexOf('/'))
          : '';
      if (parentPath.isNotEmpty) _expandPath(parentPath);
      _refresh();
      widget.onToast('目录已创建');
    } catch (e) {
      widget.onToast('创建失败：$e');
    }
  }

  void _expandPath(String path) {
    while (path.isNotEmpty) {
      _expanded.add(path);
      final split = path.lastIndexOf('/');
      if (split < 0) break;
      path = path.substring(0, split);
    }
  }

  void _changeCategory(_OpenPost tab, String category) {
    tab.doc.meta['dir'] = category;
    tab.key.currentState?.updateCategory(category);
  }

  void _relocate(String dir, String slug, String target) {
    widget.repo.movePost(dir, slug, target);
    final tab = _tabs[_postPath(dir, slug)];
    if (tab != null) _changeCategory(tab, target);
    _expandPath(target);
  }

  bool _inside(String category, String path) =>
      category == path || category.startsWith('$path/');

  void _relocateDirectory(String from, String to) {
    widget.repo.renameDir(from, to);
    for (final tab in _tabs.values) {
      final old = tab.doc.category;
      if (!tab.readme && _inside(old, from)) {
        _changeCategory(tab, to + old.substring(from.length));
      }
    }
    for (final path in _expanded.where((s) => _inside(s, from)).toList()) {
      _expanded.remove(path);
      _expanded.add(to + path.substring(from.length));
    }
    _expandPath(to);
  }

  Future<void> _renameDir(String oldPath) async {
    final input = await promptText(context, title: '重命名目录', initial: oldPath);
    if (!mounted || input == null) return;
    final newPath = input
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    if (newPath.isEmpty || newPath == oldPath) return;
    try {
      _relocateDirectory(oldPath, newPath);
      _refresh();
      widget.onChanged();
      widget.onToast('目录已重命名为 $newPath');
    } catch (e) {
      widget.onToast('重命名失败：$e');
    }
  }

  Future<void> _deleteDir(String path) async {
    final affected = _tabs.values
        .where((t) => !t.readme && _inside(t.doc.category, path))
        .toList();
    if (affected.any((t) => t.dirty || t.pending)) {
      widget.onToast('请先处理目录内的未保存文章');
      return;
    }
    final count = _tree.allDirs.firstWhere((d) => d.path == path).count;
    final ok = await confirmDialog(
      context,
      '删除目录 "$path" 及其子目录中的全部 $count 篇文章？文章将移入本机回收站。',
    );
    if (!mounted || !ok) return;
    try {
      widget.repo.deleteDir(path);
      for (final tab in affected) {
        _removeTab(tab.path);
      }
      _expanded.removeWhere((s) => _inside(s, path));
      _refresh();
      widget.onChanged();
      widget.onToast('目录已删除');
    } catch (e) {
      widget.onToast('删除失败：$e');
    }
  }

  Future<void> _renamePost(String dir, String slug) async {
    if (!canRestore(_postPath(dir, slug))) {
      widget.onToast('请先保存此文章或处理自动草稿');
      return;
    }
    try {
      final doc = widget.repo.readPost(dir, slug);
      final input = await promptText(
        context,
        title: '重命名文章',
        initial: doc.title,
        hint: '文章标题',
      );
      if (!mounted || input == null) return;
      final title = input.trim();
      if (title.isEmpty || title == doc.title) return;
      final current = widget.repo.readPost(dir, slug);
      current.meta['title'] = title;
      widget.repo.writePost(current, oldDir: dir, oldSlug: slug);
      final tab = _tabs[_postPath(dir, slug)];
      if (tab != null) {
        tab.doc = current;
        tab.key.currentState?.updateTitle(title);
      }
      _refresh();
      widget.onChanged();
      widget.onToast('已重命名为《$title》');
    } catch (e) {
      widget.onToast('重命名失败：$e');
    }
  }

  Future<void> _movePost(String dir, String slug) async {
    final current = widget.repo.readPost(dir, slug).category;
    final target = await pickDirectory(
      context,
      _tree,
      current: current,
      moving: true,
    );
    if (!mounted || target == null) return;

    try {
      _relocate(dir, slug, target);
      _refresh();
      widget.onChanged();
      widget.onToast('已移动到 ${target.isEmpty ? '根目录' : target}');
    } catch (e) {
      widget.onToast('移动失败：$e');
    }
  }

  Future<void> _importMarkdown(String dir) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['md', 'markdown'],
      dialogTitle: '选择 Markdown 文件',
    );
    if (files.isEmpty) return;
    var count = 0;
    for (final file in files) {
      try {
        final text = utf8.decode(
          await file.readAsBytes(),
          allowMalformed: true,
        );
        final doc = widget.repo.importMarkdown(text, file.name, dir);
        _expandPath(doc.category);
        count++;
      } catch (_) {
        // 单个文件失败不影响其余导入
      }
    }
    _refresh();
    widget.onChanged();
    widget.onToast(
      count == files.length
          ? '已导入 $count 篇文章'
          : '已导入 $count 篇，${files.length - count} 篇导入失败',
    );
  }

  // ---------- 拖拽 ----------

  bool _accepts(_DragData data, String targetDir) {
    if (data.isDir) {
      if (data.path.isEmpty || data.path == targetDir) return false;
      if (targetDir.startsWith('${data.path}/')) return false;
      final parent = data.path.contains('/')
          ? data.path.substring(0, data.path.lastIndexOf('/'))
          : '';
      return parent != targetDir;
    }
    return data.category != targetDir;
  }

  void _handleDrop(_DragData data, String targetDir) {
    try {
      if (data.isDir) {
        final leaf = data.path.split('/').last;
        final newPath = targetDir.isEmpty ? leaf : '$targetDir/$leaf';
        if (newPath == data.path) return;
        _relocateDirectory(data.path, newPath);
        widget.onToast('已移动到 $newPath');
      } else {
        _relocate(data.dir, data.slug, targetDir);
        widget.onToast('已移动到 ${targetDir.isEmpty ? '根目录' : targetDir}');
      }
      _expanded.add(targetDir);
      _refresh();
      widget.onChanged();
    } catch (e) {
      widget.onToast('移动失败：$e');
    }
  }

  // ---------- 右键菜单 ----------

  Future<void> _showMenu(Offset position, _Ctx ctx) async {
    // 行和背景共享右键手势，松开后仅由胜出的目标打开菜单。
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final items = <PopupMenuEntry<String>>[];
    if (ctx.kind == _CtxKind.dir) {
      items.addAll([
        _menuItem('new-post', '新建文章'),
        _menuItem('new-dir', '新建目录'),
        _menuItem('upload', '上传文章'),
        const PopupMenuDivider(),
      ]);
      if (ctx.path.isNotEmpty) {
        items.add(_menuItem('rename', '重命名'));
        items.add(_menuItem('delete', '删除', danger: true));
      }
    } else {
      items.addAll([
        _menuItem('rename', '重命名'),
        if (widget.onHistory != null) _menuItem('history', '文章历史'),
        _menuItem('move', '移动到...'),
        const PopupMenuDivider(),
        _menuItem('delete', '删除', danger: true),
      ]);
    }
    final rect = Rect.fromLTWH(position.dx, position.dy, 1, 1);
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: items,
    );
    if (!mounted || value == null) return;
    switch (value) {
      case 'new-post':
        await _createPost(ctx.path);
      case 'new-dir':
        await _createDir(ctx.path);
      case 'upload':
        await _importMarkdown(ctx.path);
      case 'rename':
        if (ctx.kind == _CtxKind.dir) {
          await _renameDir(ctx.path);
        } else {
          await _renamePost(ctx.path, ctx.slug);
        }
      case 'history':
        widget.onHistory?.call(_postPath(ctx.path, ctx.slug));
      case 'move':
        await _movePost(ctx.path, ctx.slug);
      case 'delete':
        if (ctx.kind == _CtxKind.dir) {
          await _deleteDir(ctx.path);
        } else {
          await _deletePost(ctx.path, ctx.slug);
        }
    }
  }

  PopupMenuItem<String> _menuItem(
    String value,
    String label, {
    bool danger = false,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 34,
      child: Text(
        label,
        style: mono(size: 13, color: danger ? Tone.danger : Tone.fg),
      ),
    );
  }

  Future<void> _deletePost(String dir, String slug) async {
    final path = _postPath(dir, slug);
    final tab = _tabs[path];
    if (tab != null && (tab.dirty || tab.pending)) {
      widget.onToast('请先处理草稿并保存文章');
      return;
    }
    final ok = await confirmDialog(
      context,
      '将《${widget.repo.readPost(dir, slug).title}》移入回收站？',
      action: '移入回收站',
    );
    if (!mounted || !ok) return;
    try {
      widget.repo.deletePost(dir, slug);
      _removeTab(path);
      _refresh();
      widget.onChanged();
      widget.onToast('已移入回收站');
    } catch (e) {
      widget.onToast('删除失败：$e');
    }
  }

  // ---------- 图片 ----------

  Future<void> _uploadImages() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      dialogTitle: '选择图片',
    );
    if (files.isEmpty) return;
    var count = 0;
    for (final file in files) {
      final name = file.name.replaceAll(RegExp(r'[^\w.\-\u4e00-\u9fa5]'), '');
      if (name.isEmpty) continue;
      widget.repo.saveImage(name, await file.readAsBytes());
      count++;
    }
    _refresh();
    widget.onChanged();
    widget.onToast('已上传 $count 张图片');
  }

  void _insertImage(String name) {
    final editor = _active?.key.currentState;
    if (editor == null) {
      widget.onToast('请先打开一篇文章');
      return;
    }
    editor.insertAtCursor('\n![$name](${widget.repo.imageUrl(name)})\n');
    if (_drawerOpen) setState(() => _drawerOpen = false);
    widget.onToast('已插入图片');
  }

  Future<void> _deleteImage(String name) async {
    final ok = await confirmDialog(context, '删除图片 $name？');
    if (!mounted || !ok) return;
    widget.repo.deleteImage(name);
    _refresh();
    widget.onChanged();
    widget.onToast('图片已删除');
  }

  // ---------- 构建 ----------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, area) {
        final overlay = area.maxWidth < 760;
        return CallbackShortcuts(
          bindings: {
            if (overlay && _drawerOpen && _doc != null)
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  _toggle(true),
            for (final key in [
              const SingleActivator(LogicalKeyboardKey.keyF, meta: true),
              const SingleActivator(LogicalKeyboardKey.keyF, control: true),
            ])
              key: () {
                setState(() {
                  if (overlay) {
                    _drawerOpen = true;
                  } else {
                    _collapsed = false;
                  }
                });
                _focus.requestFocus();
              },
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Row(
                  children: [
                    if (!overlay && !_collapsed)
                      SizedBox(
                        width: area.maxWidth < 1000 ? 250 : 272,
                        child: _sidebar(false),
                      ),
                    Expanded(
                      key: const ValueKey('workspace'),
                      child: _editorArea(overlay),
                    ),
                  ],
                ),
                if (overlay && (_drawerOpen || _doc == null)) ...[
                  if (_doc != null)
                    ModalBarrier(
                      color: Colors.black26,
                      onDismiss: () => _toggle(overlay),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Material(
                      elevation: _doc == null ? 0 : 6,
                      color: Tone.bg,
                      child: SizedBox(
                        width: _doc == null
                            ? double.infinity
                            : area.maxWidth.clamp(0.0, 300.0),
                        child: _sidebar(true),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sidebar(bool overlay) {
    return LayoutBuilder(
      builder: (context, box) {
        final short = box.maxHeight < 510;
        final minHeight = _imagesOpen ? 530.0 : 380.0;
        final panel = Ink(
          width: box.maxWidth,
          decoration: const BoxDecoration(
            color: Tone.bg,
            border: Border(right: BorderSide(color: Tone.border)),
          ),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  14,
                  short ? 4 : 18,
                  14,
                  short ? 4 : 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => _createPost(''),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('新建文章'),
                      ),
                    ),
                    IconButton(
                      tooltip: '新建目录',
                      onPressed: () => _createDir(''),
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 20,
                      ),
                    ),
                    IconButton(
                      tooltip: '导入 Markdown',
                      onPressed: () => _importMarkdown(''),
                      icon: const Icon(Icons.file_upload_outlined, size: 20),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: TextField(
                  controller: _search,
                  focusNode: _focus,
                  style: sans(size: 13),
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    hintText: '搜索标题或文件名',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  short ? 2 : 18,
                  14,
                  short ? 2 : 6,
                ),
                child: Row(
                  children: [
                    Text(
                      '文章目录',
                      style: sans(size: 13, weight: FontWeight.w600),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '回收站',
                      onPressed: _trash,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
                    if (overlay && _doc != null)
                      IconButton(
                        tooltip: '收起目录',
                        onPressed: () => _toggle(overlay),
                        icon: const Icon(Icons.close, size: 17),
                      ),
                  ],
                ),
              ),
              Expanded(child: _treeList()),
              const Divider(),
              ListTile(
                dense: true,
                selected: _readme,
                leading: const Icon(Icons.article_outlined, size: 18),
                title: const Text('README.md'),
                onTap: _openReadme,
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.image_outlined, size: 18),
                title: Text('图片库  ·  ${_images.length}'),
                trailing: Icon(
                  _imagesOpen ? Icons.expand_less : Icons.expand_more,
                ),
                onTap: () => setState(() => _imagesOpen = !_imagesOpen),
              ),
              if (_imagesOpen) _imageSection(),
            ],
          ),
        );
        if (box.maxHeight >= minHeight) return panel;
        return SingleChildScrollView(
          child: SizedBox(height: minHeight, child: panel),
        );
      },
    );
  }

  Widget _treeList() {
    return DragTarget<_DragData>(
      onWillAcceptWithDetails: (details) => _accepts(details.data, ''),
      onAcceptWithDetails: (details) => _handleDrop(details.data, ''),
      builder: (context, candidate, rejected) {
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapUp: (details) =>
              _showMenu(details.globalPosition, _Ctx(_CtxKind.dir, '', '')),
          child: Container(
            color: candidate.isEmpty
                ? Colors.transparent
                : Tone.accent.withValues(alpha: 0.25),
            child: ListView(
              padding: const EdgeInsets.all(4),
              children: _rows(_tree, 0),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _rows(DirNode node, int depth) {
    final widgets = <Widget>[];
    for (final dir in node.dirs) {
      if (_query.isNotEmpty) {
        final matches = _rows(dir, depth + 1);
        if (matches.isNotEmpty) {
          widgets.addAll([_dirRow(dir, depth, true), ...matches]);
        }
        continue;
      }
      final expanded = _expanded.contains(dir.path);
      widgets.add(_dirRow(dir, depth, expanded));
      if (expanded) widgets.addAll(_rows(dir, depth + 1));
    }
    for (final file in node.files) {
      if ('${file.title} ${file.fileSlug}.md'.toLowerCase().contains(_query)) {
        widgets.add(_fileRow(file, depth, node.path));
      }
    }
    return widgets;
  }

  Widget _dirRow(DirNode dir, int depth, bool expanded) {
    final row = TreeRow(
      depth: depth,
      onTap: () => setState(() {
        if (expanded) {
          _expanded.remove(dir.path);
        } else {
          _expanded.add(dir.path);
        }
      }),
      onSecondaryTapUp: (details) =>
          _showMenu(details.globalPosition, _Ctx(_CtxKind.dir, dir.path, '')),
      child: Row(
        children: [
          Icon(
            expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
            size: 14,
            color: Tone.mutedFg,
          ),
          const SizedBox(width: 2),
          const Icon(Icons.folder_outlined, size: 14, color: Tone.mutedFg),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              dir.name,
              style: mono(size: 12.5),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
          Text('${dir.count}', style: mono(size: 11, color: Tone.mutedFg)),
        ],
      ),
    );

    return DragTarget<_DragData>(
      onWillAcceptWithDetails: (details) => _accepts(details.data, dir.path),
      onAcceptWithDetails: (details) => _handleDrop(details.data, dir.path),
      builder: (context, candidate, rejected) {
        return Container(
          color: candidate.isEmpty
              ? Colors.transparent
              : Tone.accent.withValues(alpha: 0.3),
          child: Draggable<_DragData>(
            data: _DragData.dir(dir.path),
            feedback: _dragFeedback(dir.name),
            childWhenDragging: Opacity(opacity: 0.35, child: row),
            child: row,
          ),
        );
      },
    );
  }

  Widget _fileRow(PostBrief file, int depth, String category) {
    final active =
        _doc != null &&
        !_readme &&
        _doc!.fileSlug == file.fileSlug &&
        _doc!.dir == file.dir;
    final row = TreeRow(
      depth: depth,
      active: active,
      onTap: () => _openPost(file),
      onSecondaryTapUp: (details) => _showMenu(
        details.globalPosition,
        _Ctx(_CtxKind.file, file.dir, file.fileSlug),
      ),
      child: Row(
        children: [
          Icon(
            Icons.description_outlined,
            size: 16,
            color: active ? Tone.primary : Tone.mutedFg,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              file.title,
              style: sans(size: 13, color: active ? Tone.primary : Tone.fg),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
          _indicator(_postPath(file.dir, file.fileSlug)),
        ],
      ),
    );

    return DragTarget<_DragData>(
      onWillAcceptWithDetails: (details) => false,
      builder: (context, candidate, rejected) {
        return Draggable<_DragData>(
          data: _DragData.post(file.dir, file.fileSlug, category),
          feedback: _dragFeedback(file.title),
          childWhenDragging: Opacity(opacity: 0.35, child: row),
          child: Tooltip(
            message: '${file.fileSlug}.md',
            waitDuration: const Duration(milliseconds: 350),
            child: row,
          ),
        );
      },
    );
  }

  Widget _dragFeedback(String label) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Tone.primary,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: mono(size: 12, color: Colors.white)),
      ),
    );
  }

  Widget _imageSection() {
    return Container(
      height: 168,
      decoration: const BoxDecoration(
        color: Tone.card,
        border: Border(top: BorderSide(color: Tone.border)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Tone.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '~/images',
                    style: mono(size: 11, color: Tone.mutedFg),
                  ),
                ),
                InkWell(
                  onTap: _uploadImages,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      '+ 上传',
                      style: mono(size: 11, color: Tone.primary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _images.isEmpty
                ? Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '无图片',
                        style: mono(size: 11, color: Tone.mutedFg),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 4,
                    ),
                    itemCount: _images.length,
                    itemBuilder: (context, index) {
                      final name = _images[index];
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: InkWell(
                          onTap: () => _insertImage(name),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.image_outlined,
                                  size: 13,
                                  color: Tone.mutedFg,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: mono(size: 11.5),
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _deleteImage(name),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Text(
                                      '×',
                                      style: mono(
                                        size: 13,
                                        color: Tone.mutedFg,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _indicator(String path) {
    final tab = _tabs[path];
    final ws = widget.workspace;
    final (label, color) = ws?.pendingConflict == path
        ? ('冲突待处理', Tone.danger)
        : tab?.dirty == true
        ? ('未保存', Tone.accent)
        : (tab?.pending ?? _draftPaths.contains(path))
        ? ('有自动草稿', Tone.accent)
        : ws?.changes.contains(path) == true
        ? ('未发布', Tone.primary)
        : ('', Colors.transparent);
    if (label.isEmpty) return const SizedBox.shrink();
    return Tooltip(
      message: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Icon(Icons.circle, color: color, size: 8),
      ),
    );
  }

  Widget _tabStrip() {
    return Container(
      height: 38,
      color: Tone.bg,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in _tabs.values)
                    Material(
                      key: tab.anchor,
                      color: tab == _active ? Colors.white : Tone.bg,
                      child: InkWell(
                        onTap: () => setState(() => _activate(tab)),
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.only(left: 10),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: tab == _active
                                    ? Tone.primary
                                    : Tone.border,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Tooltip(
                                message: tab.path,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 155,
                                  ),
                                  child: Text(
                                    tab.readme ? 'README' : tab.doc.title,
                                    style: sans(
                                      size: 12,
                                      color: tab == _active
                                          ? Tone.primary
                                          : Tone.fg,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              _indicator(tab.path),
                              IconButton(
                                tooltip: '关闭标签',
                                onPressed: () => _close(tab),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close, size: 14),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: '文章大纲',
            onPressed: () => _active?.key.currentState?.navigateOutline(),
            icon: const Icon(Icons.toc, size: 20),
          ),
          PopupMenuButton<String>(
            tooltip: '所有标签',
            icon: const Icon(Icons.expand_more, size: 18),
            onSelected: (path) => setState(() => _activate(_tabs[path]!)),
            itemBuilder: (_) => [
              for (final tab in _tabs.values)
                CheckedPopupMenuItem(
                  value: tab.path,
                  checked: tab == _active,
                  child: Text(
                    tab.readme ? 'README' : tab.doc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _editorArea(bool overlay) {
    if (_active != null) {
      return Column(
        children: [
          _tabStrip(),
          Expanded(
            child: IndexedStack(
              index: _tabs.values.toList().indexOf(_active!),
              children: [
                for (final tab in _tabs.values)
                  TickerMode(
                    key: ObjectKey(tab),
                    enabled: tab == _active,
                    child: ExcludeFocus(
                      excluding: tab != _active,
                      child: EditorView(
                        key: tab.key,
                        repo: widget.repo,
                        doc: tab.doc,
                        readme: tab.readme,
                        onToggle: () => _toggle(overlay),
                        onDirty: () {
                          if (mounted) setState(() {});
                        },
                        onHistory: widget.onHistory == null || tab.readme
                            ? null
                            : () => widget.onHistory!(tab.path),
                        onSaved: (saved) {
                          tab.doc = saved;
                          if (!tab.readme) _expandPath(saved.category);
                          _refresh();
                          widget.onChanged();
                        },
                        onDeleted: () {
                          _removeTab(tab.path);
                          _refresh();
                          widget.onChanged();
                        },
                        onToast: widget.onToast,
                        onImagesChanged: () {
                          _refresh();
                          widget.onChanged();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: '切换侧栏',
            icon: const Icon(Icons.view_sidebar_outlined),
            onPressed: () => _toggle(overlay),
          ),
        ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset('assets/icon.png', width: 60, height: 60),
                  const SizedBox(height: 20),
                  Text(
                    '选择一篇文章开始编辑',
                    style: sans(size: 20, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '从左侧打开文章，或导入 Markdown 文件',
                    style: sans(color: Tone.mutedFg),
                  ),
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    onPressed: () => _createPost(''),
                    icon: const Icon(Icons.add),
                    label: const Text('开始写作'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
