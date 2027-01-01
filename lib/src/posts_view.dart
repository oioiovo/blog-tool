import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'doc.dart';
import 'directory_picker.dart';
import 'new_post_dialog.dart';
import 'editor_view.dart';
import 'repo.dart';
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
  });

  final BlogRepo repo;
  final ValueChanged<String> onToast;

  /// 内容发生变化（保存/删除/移动），用于刷新 git 状态
  final VoidCallback onChanged;

  @override
  State<PostsView> createState() => PostsViewState();
}

class PostsViewState extends State<PostsView> {
  var _editorKey = GlobalKey<EditorViewState>();
  (bool, String?, String?)? _opened;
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

  bool get dirty => _editorKey.currentState?.dirty ?? false;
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

  PostDoc? _doc;
  bool _readme = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final tree = widget.repo.readTree();
    _tree = tree;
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
        _doc = doc;
        _readme = false;
      });
    } catch (e) {
      widget.onToast('打开失败：$e');
    }
  }

  void _openReadme() {
    setState(() {
      _drawerOpen = false;
      _doc = PostDoc(
        dir: '',
        fileSlug: 'README',
        meta: {},
        content: widget.repo.readReadme(),
      );
      _readme = true;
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
        _doc = doc;
        _readme = false;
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

  void _changeCategory(String category) {
    _doc!.meta['dir'] = category;
    _editorKey.currentState?.updateCategory(category);
  }

  void _relocate(String dir, String slug, String target) {
    widget.repo.movePost(dir, slug, target);
    if (!_readme && _doc?.dir == dir && _doc?.fileSlug == slug) {
      _changeCategory(target);
    }
    _expandPath(target);
  }

  bool _inside(String category, String path) =>
      category == path || category.startsWith('$path/');

  void _relocateDirectory(String from, String to) {
    widget.repo.renameDir(from, to);
    final active = _doc?.category;
    if (!_readme && active != null && _inside(active, from)) {
      _changeCategory(to + active.substring(from.length));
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
    final count = _tree.allDirs.firstWhere((d) => d.path == path).count;
    final ok = await confirmDialog(
      context,
      '删除目录 "$path" 及其子目录中的全部 $count 篇文章？文件也将被删除。',
    );
    if (!mounted || !ok) return;
    try {
      widget.repo.deleteDir(path);
      if (!_readme && _inside(_doc?.category ?? '', path)) _doc = null;
      _expanded.removeWhere((s) => _inside(s, path));
      _refresh();
      widget.onChanged();
      widget.onToast('目录已删除');
    } catch (e) {
      widget.onToast('删除失败：$e');
    }
  }

  Future<void> _renamePost(String dir, String slug) async {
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
      if (!_readme && _doc?.fileSlug == slug && _doc?.dir == dir) {
        _doc = current;
        _editorKey.currentState?.updateTitle(title);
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
    final ok = await confirmDialog(context, '删除文章 "$slug.md"？');
    if (!mounted || !ok) return;
    try {
      widget.repo.deletePost(dir, slug);
      if (_doc != null && _doc!.fileSlug == slug && _doc!.dir == dir) {
        setState(() {
          _doc = null;
          _readme = false;
        });
      }
      _refresh();
      widget.onChanged();
      widget.onToast('已删除');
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
    final editor = _editorKey.currentState;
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
                    if (overlay && _doc != null)
                      IconButton(
                        tooltip: '收起目录',
                        onPressed: () => _toggle(overlay),
                        icon: const Icon(Icons.close, size: 17),
                      )
                    else
                      Text(
                        'content/posts',
                        style: mono(size: 11, color: Tone.mutedFg),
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

  Widget _editorArea(bool overlay) {
    final path = (_readme, _doc?.dir, _doc?.fileSlug);
    if (_opened != path) {
      _opened = path;
      _editorKey = GlobalKey<EditorViewState>();
    }
    if (_readme && _doc != null) {
      return EditorView(
        key: _editorKey,
        onToggle: () => _toggle(overlay),
        repo: widget.repo,
        doc: _doc,
        readme: true,
        onSaved: (_) {
          _refresh();
          widget.onChanged();
        },
        onDeleted: () {},
        onToast: widget.onToast,
        onImagesChanged: () {
          _refresh();
          widget.onChanged();
        },
      );
    }
    final doc = _doc;
    if (doc != null) {
      return EditorView(
        key: _editorKey,
        onToggle: () => _toggle(overlay),
        repo: widget.repo,
        doc: doc,
        onSaved: (saved) {
          _expandPath(saved.category);
          setState(() => _doc = saved);
          _refresh();
          widget.onChanged();
        },
        onDeleted: () {
          setState(() {
            _doc = null;
            _readme = false;
          });
          _refresh();
          widget.onChanged();
        },
        onToast: widget.onToast,
        onImagesChanged: () {
          _refresh();
          widget.onChanged();
        },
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
