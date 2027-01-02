import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'doc.dart';
import 'tag_editor.dart';
import 'outline.dart';
import 'preview_blocks.dart';
import 'local_image.dart';
import 'repo.dart';
import 'ui.dart';

enum EditorMode { edit, split, preview }

class EditorView extends StatefulWidget {
  const EditorView({
    super.key,
    required this.repo,
    required this.onToggle,
    required this.onSaved,
    required this.onDeleted,
    required this.onToast,
    required this.onImagesChanged,
    this.doc,
    this.onDirty,
    this.onHistory,
    this.newDir = '',
    this.readme = false,
  });

  final VoidCallback? onDirty, onHistory;
  final BlogRepo repo;
  final VoidCallback onToggle;

  /// 已存在的文章；为 null 表示新建
  final PostDoc? doc;
  final String newDir;
  final bool readme;
  final ValueChanged<PostDoc> onSaved;
  final VoidCallback onDeleted;
  final ValueChanged<String> onToast;
  final VoidCallback onImagesChanged;

  @override
  State<EditorView> createState() => EditorViewState();
}

class EditorViewState extends State<EditorView> {
  late final TextEditingController _title;
  // 保留旧版草稿中的文件名、日期、目录槽位，恢复时忽略这些只读字段。
  late final TextEditingController _slug;
  late final TextEditingController _date;
  late final TextEditingController _tags;
  late final _visibility = TextEditingController(
    text: widget.doc?.hidden == true ? 'hidden' : 'public',
  );
  bool get _hidden => _visibility.text == 'hidden';
  late final TextEditingController _dir;
  late final TextEditingController _content;

  EditorMode? _preference;
  bool _busy = false;
  List<TextEditingController> get _fields => [
    _title,
    _slug,
    _date,
    _tags,
    _dir,
    _content,
    _visibility,
  ];
  late List<String> _saved;
  void _snapshot() {
    _saved = [for (final c in _fields) c.text];
    _wasDirty = false;
  }

  void updateTitle(String title) {
    _saved[_fields.indexOf(_title)] = title;
    _title.text = title;
  }

  void updateCategory(String category) {
    _saved[_fields.indexOf(_dir)] = category;
    _dir.text = category;
  }

  bool get dirty => _dirty;
  Timer? _timer;
  late final File? _draft;
  List<String>? _recover;
  String get _draftJson => jsonEncode({
    'fields': [for (final c in _fields) c.text],
  });
  bool saveDraftForClose() {
    if (_draft == null || _recover != null) {
      widget.onToast('请先保存或处理自动草稿');
      return false;
    }
    _persist();
    try {
      if (_draft.existsSync() && _draft.readAsStringSync() == _draftJson) {
        return true;
      }
    } on FileSystemException {
      // 保留标签以免丢失内容。
    }
    widget.onToast('草稿写入失败，已保留标签');
    return false;
  }

  void _persist() {
    final file = _draft;
    if (file == null || _recover != null) return;
    try {
      if (!_dirty) {
        if (file.existsSync()) file.deleteSync();
        return;
      }
      file.parent.createSync(recursive: true);
      File('${file.path}.tmp').writeAsStringSync(_draftJson, flush: true);
      File('${file.path}.tmp').renameSync(file.path);
    } on FileSystemException {
      widget.onToast('自动保存失败，请手动保存');
    }
  }

  void _restore() {
    final values = _recover!;
    _recover = null;
    for (var i = 0; i < values.length; i++) {
      final field = _fields[i];
      if (field == _slug || field == _date || field == _dir) {
        continue;
      }
      field.text = values[i];
    }
    setState(() {});
  }

  @override
  void reassemble() {
    super.reassemble();
    if (_saved.length == 6) {
      _saved.add(_visibility.text);
      _recover?.add(_visibility.text);
      _visibility.addListener(_onContentChanged);
    }
  }

  bool get _dirty =>
      _fields.asMap().entries.any((e) => e.value.text != _saved[e.key]);

  @override
  void initState() {
    super.initState();
    final doc = widget.doc;
    _title = TextEditingController(text: doc?.meta['title'] ?? '');
    _slug = TextEditingController(text: doc?.fileSlug ?? '');
    _date = TextEditingController(
      text: doc?.date ?? (widget.readme ? '' : todayIso()),
    );
    _tags = TextEditingController(
      text: jsonEncode(doc?.tags ?? const <String>[]),
    );
    // 分类 dir 与文件实际位置解耦：初值取 frontmatter 的 dir，新建文章时沿用所在目录
    _dir = TextEditingController(text: doc?.category ?? widget.newDir);
    _content = MarkdownController(text: doc?.content ?? '');
    _snapshot();
    _draft = widget.repo.draftFile(
      widget.readme ? 'README' : '${doc?.dir}/${doc?.fileSlug}',
    );
    if (_draft?.existsSync() ?? false) {
      try {
        final draft = jsonDecode(_draft!.readAsStringSync());
        final fields = draft is Map ? draft['fields'] : draft;
        if (fields is! List || fields.any((v) => v is! String)) {
          throw const FormatException('草稿格式错误');
        }
        final values = fields.cast<String>();
        if (draft is List) {
          // 旧版数组草稿可能含摘要，没有可见性设置，沿用原文状态。
          if (values.length == 7) values.removeAt(5);
          if (values.length == 6) values.add(_visibility.text);
        }
        if (values.length == _fields.length) {
          _recover = values;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onDirty?.call();
          });
        }
      } on FormatException {
        /* 保留损坏的文件以便手动恢复 */
      }
    }
    for (final c in _fields) {
      c.addListener(_onContentChanged);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _persist();
    for (final c in _fields) {
      c.removeListener(_onContentChanged);
    }
    _title.dispose();
    _slug.dispose();
    _date.dispose();
    _tags.dispose();
    _visibility.dispose();
    _dir.dispose();
    _bodyFocus.dispose();
    _content.dispose();
    super.dispose();
  }

  final _bodyFocus = FocusNode();
  final _textKey = GlobalKey();
  bool _wasDirty = false;
  bool get pendingRecovery => _recover != null;

  Future<void> navigateOutline() async {
    final offset = await showOutline(context, _content.text);
    if (offset == null || !mounted) return;
    if (_preference == EditorMode.preview) {
      setState(() => _preference = EditorMode.edit);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bodyFocus.requestFocus();
      _content.selection = TextSelection.collapsed(offset: offset);
      void reveal(Element element) {
        if (element is StatefulElement && element.state is EditableTextState) {
          (element.state as EditableTextState).bringIntoView(
            TextPosition(offset: offset),
          );
        } else {
          element.visitChildren(reveal);
        }
      }

      _textKey.currentContext?.visitChildElements(reveal);
    });
  }

  void _onContentChanged() {
    if (_dirty != _wasDirty) {
      _wasDirty = _dirty;
      widget.onDirty?.call();
    }
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), _persist);
    if (mounted) setState(() {});
  }

  /// 供侧栏插入图片等外部内容使用
  void insertAtCursor(String text) {
    final value = _content.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final updated = value.text.replaceRange(start, end, text);
    _content.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_recover != null) {
      widget.onToast("请先恢复或放弃自动草稿");
      return;
    }
    setState(() => _busy = true);
    try {
      if (widget.readme) {
        widget.repo.writeReadme(_content.text);
        _snapshot();
        _persist();
        widget.onToast('README.md 已保存');
        widget.onSaved(
          PostDoc(
            dir: '',
            fileSlug: 'README',
            meta: {},
            content: _content.text,
          ),
        );
        return;
      }

      final titleText = _title.text.trim();
      final slugText = widget.doc?.fileSlug ?? widget.repo.newPostId();

      // 文件落在实际目录，frontmatter 的 dir 只表示分类，两者互不覆盖
      final physicalDir = widget.doc?.dir ?? '';
      final doc = PostDoc(
        dir: physicalDir,
        fileSlug: slugText,
        meta: Map<String, String>.of(widget.doc?.meta ?? {'slug': slugText}),
        content: _content.text,
      );
      doc.applyMeta(
        title: titleText.isEmpty ? slugText : titleText,
        date: widget.doc?.date ?? _date.text,
        tags: parseTags(_tags.text),
        dir: widget.doc?.category ?? widget.newDir,
      );
      doc.hidden = _hidden;
      widget.repo.writePost(
        doc,
        oldDir: widget.doc?.dir,
        oldSlug: widget.doc?.fileSlug,
      );
      _snapshot();
      _persist();
      widget.onToast('已保存');
      widget.onSaved(doc);
    } catch (e) {
      widget.onToast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (widget.readme) {
      widget.onToast('README.md 不可删除');
      return;
    }
    final doc = widget.doc;
    if (doc == null) {
      widget.onToast('尚未保存的文章无需删除');
      return;
    }
    if (dirty || pendingRecovery) {
      widget.onToast('请先处理草稿并保存文章');
      return;
    }
    final ok = await confirmDialog(
      context,
      '将《${doc.title}》移入回收站？',
      action: '移入回收站',
    );
    if (!ok) return;
    try {
      widget.repo.deletePost(doc.dir, doc.fileSlug);
      widget.onToast('已移入回收站');
      widget.onDeleted();
    } catch (e) {
      widget.onToast('删除失败：$e');
    }
  }

  Future<void> _pickImage() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      dialogTitle: '选择图片',
    );
    if (files.isEmpty) return;
    var inserted = 0;
    for (final file in files) {
      final name = file.name.replaceAll(RegExp(r'[^\w.\-\u4e00-\u9fa5]'), '');
      if (name.isEmpty) continue;
      final bytes = await file.readAsBytes();
      final saved = widget.repo.saveImage(name, bytes);
      insertAtCursor('\n![$saved](${widget.repo.imageUrl(saved)})\n');
      inserted++;
    }
    if (inserted > 0) {
      widget.onToast('已插入 $inserted 张图片');
      widget.onImagesChanged();
    }
  }

  String get _stats {
    final text = _content.text;
    final words = wordCount(text);
    final minutes = (words / 300).ceil();
    return '$words 字 · 约 ${minutes < 1 ? 1 : minutes} 分钟';
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final narrow = box.maxWidth < 720;
          final short = box.maxHeight < 540;
          final mode =
              _preference ?? (narrow ? EditorMode.edit : EditorMode.split);
          return Column(
            children: [
              _toolbar(mode, short),
              ConstrainedBox(
                constraints: BoxConstraints(
                  // 属性可单独滚动，给编辑工具栏和正文保留空间。
                  maxHeight: (box.maxHeight - 175).clamp(75.0, 400.0),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (_recover != null)
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('发现未保存的自动草稿'),
                            TextButton(
                              onPressed: _restore,
                              child: const Text('恢复到编辑器'),
                            ),
                            TextButton(
                              onPressed: () async {
                                if (await confirmDialog(context, '放弃这份自动草稿？') &&
                                    mounted) {
                                  setState(() => _recover = null);
                                  widget.onDirty?.call();
                                  _persist();
                                }
                              },
                              child: const Text('放弃草稿'),
                            ),
                          ],
                        ),
                      if (!widget.readme) _articleHeader(narrow, short),
                    ],
                  ),
                ),
              ),
              Expanded(child: _contentArea(mode, narrow)),
              if (box.maxHeight > 300) ...[
                const Divider(),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: short ? 4 : 9,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _dirty ? Icons.circle : Icons.check,
                        size: 12,
                        color: _dirty
                            ? context.tone.accent
                            : context.tone.primary,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        _dirty ? '未保存' : '已保存到本地',
                        style: sans(size: 12, color: context.tone.mutedFg),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '$_stats    Markdown   UTF-8',
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: sans(size: 12, color: context.tone.mutedFg),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _toolbar(EditorMode mode, bool short) {
    final path = widget.readme
        ? 'README.md'
        : [
            'posts',
            if (widget.doc?.dir.isNotEmpty ?? false) widget.doc!.dir,
            '${widget.doc?.fileSlug}.md',
          ].join('  /  ');
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: short ? 2 : 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.tone.border)),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            IconButton(
              tooltip: '切换侧栏',
              onPressed: widget.onToggle,
              icon: const Icon(Icons.view_sidebar_outlined, size: 19),
            ),
            Expanded(
              child: Tooltip(
                message: path,
                child: Text(
                  box.maxWidth < 680 ? path.split('  /  ').last : path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(size: 13, color: context.tone.mutedFg),
                ),
              ),
            ),
            if (box.maxWidth >= 480)
              _modeSwitch(mode)
            else
              PopupMenuButton<EditorMode>(
                tooltip: '切换编辑模式',
                initialValue: mode,
                icon: Icon(
                  [
                    Icons.edit_outlined,
                    Icons.view_column_outlined,
                    Icons.visibility_outlined,
                  ][mode.index],
                ),
                onSelected: (m) => setState(() => _preference = m),
                itemBuilder: (_) => [
                  for (final m in EditorMode.values)
                    PopupMenuItem(
                      value: m,
                      child: Text(['编辑', '分屏', '预览'][m.index]),
                    ),
                ],
              ),
            if (box.maxWidth > 860) const Spacer(),
            const SizedBox(width: 8),
            if (box.maxWidth > 540)
              _outlineButton(
                icon: Icons.image_outlined,
                label: '图片',
                onTap: _pickImage,
              )
            else
              IconButton(
                tooltip: '图片',
                onPressed: _pickImage,
                icon: const Icon(Icons.image_outlined),
              ),
            const SizedBox(width: 10),
            FilledButton(
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              onPressed: _busy ? null : _save,
              child: const Text('保存'),
            ),
            if (!widget.readme)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz),
                tooltip: '文章操作',
                onSelected: _articleAction,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'visibility',
                    child: Row(
                      children: [
                        Icon(
                          _hidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 17,
                        ),
                        const SizedBox(width: 10),
                        Text(_hidden ? '恢复公开展示' : '在博客中隐藏'),
                      ],
                    ),
                  ),
                  if (widget.doc case final doc?) ...[
                    _linkItem('id', Icons.tag, '复制文章 ID', doc.slug),
                    _linkItem(
                      'url',
                      Icons.link,
                      '复制访问链接',
                      widget.repo.postUrl(doc.slug),
                    ),
                    const PopupMenuItem(
                      value: 'open',
                      child: Row(
                        children: [
                          Icon(Icons.open_in_new, size: 17),
                          SizedBox(width: 10),
                          Text('在浏览器中打开'),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                  ],
                  if (widget.onHistory != null)
                    PopupMenuItem(value: 'history', child: Text('文章历史')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      '删除文章',
                      style: TextStyle(color: context.tone.danger),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _outlineButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          border: Border.all(
            color: color == context.tone.danger
                ? context.tone.danger
                : context.tone.border,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(label, style: sans(size: 12, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _modeSwitch(EditorMode current) {
    Widget item(String label, EditorMode mode) {
      final active = current == mode;
      return InkWell(
        onTap: () => setState(() => _preference = mode),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          color: active ? context.tone.selected : Colors.transparent,
          child: Text(
            label,
            style: sans(
              size: 13,
              color: active ? context.tone.primary : context.tone.fg,
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: context.tone.border),
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item('编辑', EditorMode.edit),
          Container(width: 1, height: 14, color: context.tone.border),
          item('分屏', EditorMode.split),
          Container(width: 1, height: 14, color: context.tone.border),
          item('预览', EditorMode.preview),
        ],
      ),
    );
  }

  PopupMenuItem<String> _linkItem(
    String action,
    IconData icon,
    String label,
    String value,
  ) {
    return PopupMenuItem(
      value: action,
      child: Row(
        children: [
          Icon(icon, size: 17),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label),
                Tooltip(
                  message: value,
                  child: Text(
                    value,
                    style: mono(size: 11, color: context.tone.mutedFg),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _articleAction(String action) async {
    if (action == 'visibility') {
      _visibility.text = _hidden ? 'public' : 'hidden';
      widget.onToast(
        _hidden ? '保存并发布后，博客将隐藏此文。公开仓库仍可查看源码。' : '保存并发布后，博客将恢复展示此文',
      );
      return;
    }
    if (action == 'delete') {
      await _delete();
      return;
    }
    if (action == 'history') {
      widget.onHistory?.call();
      return;
    }
    final doc = widget.doc;
    if (doc == null) return;
    try {
      if (action == 'open') {
        final uri = Uri.tryParse(widget.repo.postUrl(doc.slug));
        if (uri == null ||
            !{'http', 'https'}.contains(uri.scheme) ||
            uri.host.isEmpty) {
          widget.onToast('请先配置有效的站点网址');
          return;
        }
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
            mounted) {
          widget.onToast('无法打开文章链接');
        }
        return;
      }
      final copyId = action == 'id';
      await Clipboard.setData(
        ClipboardData(text: copyId ? doc.slug : widget.repo.postUrl(doc.slug)),
      );
      if (mounted) widget.onToast(copyId ? '已复制文章 ID' : '已复制访问链接');
    } catch (_) {
      if (mounted) widget.onToast(action == 'open' ? '无法打开文章链接' : '复制失败');
    }
  }

  Widget _articleHeader(bool narrow, bool short) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        narrow ? 14 : 26,
        short ? 5 : 14,
        narrow ? 14 : 26,
        short ? 2 : 8,
      ),
      decoration: BoxDecoration(
        color: context.tone.card,
        border: Border(bottom: BorderSide(color: context.tone.border)),
      ),
      child: Column(
        children: [
          TextField(
            controller: _title,
            style: sans(
              size: narrow || short ? 21 : 26,
              weight: FontWeight.w600,
            ),
            decoration: const InputDecoration(
              hintText: '标题',
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
          const SizedBox(height: 6),
          if (_hidden)
            Text(
              '已设为隐藏 · 发布后不在博客展示',
              style: sans(size: 12, color: context.tone.mutedFg),
            ),
          TagEditor(
            tags: parseTags(_tags.text),
            suggestions: widget.repo.tagSuggestions,
            onChanged: (values) => _tags.text = jsonEncode(values),
          ),
          if (_date.text.isNotEmpty || _dir.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Row(
                children: [
                  if (_date.text.isNotEmpty) ...[
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 14,
                      color: context.tone.mutedFg,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _date.text,
                      style: sans(size: 12, color: context.tone.mutedFg),
                    ),
                    const SizedBox(width: 16),
                  ],
                  if (_dir.text.isNotEmpty) ...[
                    Icon(
                      Icons.folder_outlined,
                      size: 16,
                      color: context.tone.mutedFg,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Tooltip(
                        message: _dir.text,
                        child: Text(
                          _dir.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(size: 12, color: context.tone.mutedFg),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _contentArea(EditorMode mode, bool narrow) {
    switch (mode) {
      case EditorMode.edit:
        return _editorPane();
      case EditorMode.preview:
        return _previewPane();
      case EditorMode.split:
        return Flex(
          direction: narrow ? Axis.vertical : Axis.horizontal,
          children: [
            Expanded(
              child: narrow ? _editorPane() : _pane('MARKDOWN', _editorPane()),
            ),
            if (narrow) const Divider() else const VerticalDivider(),
            Expanded(
              child: narrow ? _previewPane() : _pane('实时预览', _previewPane()),
            ),
          ],
        );
    }
  }

  Widget _pane(String label, Widget child) => ColoredBox(
    color: label == 'MARKDOWN' ? context.tone.bg : context.tone.panel,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text(
            label,
            style: sans(
              size: 12,
              color: context.tone.mutedFg,
              weight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );

  Widget _editorPane() {
    return TextField(
      key: _textKey,
      focusNode: _bodyFocus,
      controller: _content,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: mono(size: 13.5, height: 1.75),
      cursorWidth: 2,
      decoration: const InputDecoration(
        hintText: '在此输入 Markdown 正文',
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.all(20),
      ),
    );
  }

  Widget _previewPane() {
    final spacing = ReadingSpacing();
    return Container(
      color: context.tone.panel,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 80),
        child: MarkdownBody(
          data: _content.text,
          builders: {'pre': PreviewBlockBuilder()},
          paddingBuilders: {
            for (final tag in ['p', 'blockquote', 'li', 'h2']) tag: spacing,
          },
          selectable: true,
          styleSheet: markdownSheet(context),
          onTapLink: (text, href, title) {},
          sizedImageBuilder: (config) => _buildImage(config.uri.toString()),
        ),
      ),
    );
  }

  Widget _buildImage(String ref) {
    final localPath = widget.repo.localImagePath(ref);
    if (localPath != null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: ZoomableImage(
          LocalImage(localPath, error: _missingImage(ref, reason: '图片解码失败')),
        ),
      );
    }
    if (ref.startsWith('http://') || ref.startsWith('https://')) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: Image.network(
          ref,
          errorBuilder: (_, _, _) => _missingImage(ref, reason: '网络图片加载失败'),
        ),
      );
    }
    return _missingImage(ref);
  }

  Widget _missingImage(String ref, {String reason = '图片缺失'}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.tone.muted,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$reason：$ref',
        style: sans(size: 12, color: context.tone.mutedFg),
      ),
    );
  }
}
