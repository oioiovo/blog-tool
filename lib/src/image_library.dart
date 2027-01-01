import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'preview_blocks.dart';
import 'repo.dart';
import 'ui.dart';

class _Folder {
  final folders = <String, _Folder>{};
  final files = <String>[];
  int count = 0;

  void add(String path) {
    var node = this;
    for (final part in p.posix.split(p.posix.dirname(path))) {
      if (part == '.') continue;
      node = node.folders.putIfAbsent(part, _Folder.new);
      node.count++;
    }
    node.files.add(path);
  }
}

class ImageLibrary extends StatelessWidget {
  const ImageLibrary({
    super.key,
    required this.repo,
    required this.images,
    required this.expanded,
    required this.onToggle,
    required this.onInsert,
    required this.onDelete,
  });

  final BlogRepo repo;
  final List<String> images;
  final Set<String> expanded;
  final ValueChanged<String> onToggle, onInsert, onDelete;

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) {
      return Center(
        child: Text('无图片', style: sans(size: 12, color: context.tone.mutedFg)),
      );
    }
    final root = _Folder();
    for (final path in images) {
      root.add(path);
    }
    final rows = <Widget>[];
    void append(_Folder folder, String prefix, int depth) {
      final indent = 8.0 + depth.clamp(0, 4) * 12;
      for (final entry in folder.folders.entries) {
        final path = p.posix.join(prefix, entry.key);
        final open = expanded.contains(path);
        rows.add(
          InkWell(
            key: ValueKey('folder:$path'),
            onTap: () => onToggle(path),
            child: Container(
              height: 32,
              padding: EdgeInsets.only(left: indent, right: 14),
              child: Row(
                children: [
                  Icon(
                    open ? Icons.expand_more : Icons.chevron_right,
                    size: 16,
                    color: context.tone.mutedFg,
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    open ? Icons.folder_open_outlined : Icons.folder_outlined,
                    size: 17,
                    color: open ? context.tone.primary : context.tone.mutedFg,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Tooltip(
                      message: path,
                      child: Text(
                        entry.key,
                        overflow: TextOverflow.ellipsis,
                        style: sans(size: 13, weight: FontWeight.w500),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${entry.value.count}',
                    style: mono(size: 11, color: context.tone.mutedFg),
                  ),
                ],
              ),
            ),
          ),
        );
        if (open) append(entry.value, path, depth + 1);
      }
      for (final path in folder.files) {
        rows.add(
          InkWell(
            key: ValueKey('image:$path'),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  _Viewer(repo: repo, files: folder.files, initial: path),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(indent + 4, 4, 6, 4),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 36,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      border: Border.all(color: context.tone.border),
                      borderRadius: BorderRadius.circular(5),
                      color: context.tone.muted,
                    ),
                    child: _Picture(repo, path, thumbnail: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: path,
                      child: Text(
                        p.posix.basename(path),
                        style: sans(size: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '插入文章',
                    onPressed: () => onInsert(path),
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    iconSize: 16,
                    color: context.tone.primary,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 32,
                    ),
                  ),
                  IconButton(
                    tooltip: '删除图片',
                    onPressed: () => onDelete(path),
                    icon: const Icon(Icons.delete_outline),
                    iconSize: 16,
                    color: context.tone.mutedFg,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 32,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    append(root, '', 0);
    return ListView.builder(
      key: const PageStorageKey('image-library'),
      primary: false,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i],
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture(this.repo, this.name, {this.thumbnail = false});
  final BlogRepo repo;
  final String name;
  final bool thumbnail;
  @override
  Widget build(BuildContext context) {
    final path = repo.localImagePath(repo.imageUrl(name));
    final error = Icon(
      Icons.broken_image_outlined,
      size: thumbnail ? 18 : 48,
      color: context.tone.mutedFg,
    );
    if (path == null) return error;
    if (path.toLowerCase().endsWith('.svg')) {
      return SvgPreview(
        path,
        key: ValueKey((path, File(path).statSync().modified)),
        fit: BoxFit.contain,
        thumbnail: thumbnail,
      );
    }
    return Image.file(
      File(path),
      fit: BoxFit.contain,
      cacheWidth: thumbnail ? 132 : null,
      errorBuilder: (_, _, _) => error,
    );
  }
}

class _Viewer extends StatefulWidget {
  const _Viewer({
    required this.repo,
    required this.files,
    required this.initial,
  });
  final BlogRepo repo;
  final List<String> files;
  final String initial;
  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late int index = widget.files.indexOf(widget.initial);

  void move(int delta) {
    final next = index + delta;
    if (next >= 0 && next < widget.files.length) setState(() => index = next);
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.files[index];
    final count = widget.files.length;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => move(1),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          insetPadding: const EdgeInsets.all(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: path,
                        child: Text(
                          path,
                          style: mono(size: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭预览',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ColoredBox(
                  color: context.tone.bg,
                  child: SizedBox.expand(
                    child: InteractiveViewer(
                      key: ValueKey(path),
                      maxScale: 10,
                      child: _Picture(widget.repo, path),
                    ),
                  ),
                ),
              ),
              if (count > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: '上一张',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: index > 0 ? () => move(-1) : null,
                    ),
                    Text('${index + 1} / $count', style: mono(size: 12)),
                    IconButton(
                      tooltip: '下一张',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: index < count - 1 ? () => move(1) : null,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
