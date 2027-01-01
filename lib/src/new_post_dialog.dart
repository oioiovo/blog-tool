import 'package:flutter/material.dart';
import 'doc.dart';
import 'directory_picker.dart';
import 'ui.dart';

typedef NewPost = ({String title, String category});

class NewPostDialog extends StatefulWidget {
  const NewPostDialog({
    super.key,
    required this.tree,
    required this.initialDir,
  });
  final DirNode tree;
  final String initialDir;
  @override
  State<NewPostDialog> createState() => _NewPostDialogState();
}

class _NewPostDialogState extends State<NewPostDialog> {
  late String category = widget.initialDir;
  String title = '';
  void submit() {
    if (title.isEmpty) return;
    Navigator.pop(context, (title: title, category: category));
  }

  Widget _folderName(String path) {
    final name = path.isEmpty ? '根目录' : path;
    return Tooltip(
      message: name,
      child: Text(
        name,
        style: sans(size: 14),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).width < 420 ||
        MediaQuery.sizeOf(context).height < 420;
    final pad = compact ? 16.0 : 24.0;
    final label = sans(size: 13, weight: FontWeight.w600);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
    );
    return AlertDialog(
      backgroundColor: context.tone.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.all(12),
      titlePadding: EdgeInsets.fromLTRB(pad, pad - 4, pad - 6, 0),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: context.tone.selected,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.note_add_outlined,
              color: context.tone.primary,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text('新建文章', style: sans(size: 18, weight: FontWeight.w600)),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.pop(context),
            icon: Icon(Icons.close, size: 19, color: context.tone.mutedFg),
          ),
        ],
      ),
      scrollable: true,
      contentPadding: EdgeInsets.fromLTRB(
        pad,
        compact ? 10 : 20,
        pad,
        compact ? 14 : 24,
      ),
      content: SizedBox(
        width: 404,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('文章标题', style: label),
            const SizedBox(height: 7),
            TextField(
              key: const ValueKey('new-post-title'),
              autofocus: true,
              style: sans(size: 15),
              decoration: InputDecoration(
                hintText: '输入文章标题',
                hintStyle: sans(size: 14, color: context.tone.mutedFg),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 13,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(7),
                  borderSide: BorderSide(
                    color: context.tone.primary,
                    width: 1.5,
                  ),
                ),
              ),
              onChanged: (value) => setState(() => title = value.trim()),
              onSubmitted: (_) => submit(),
            ),
            SizedBox(height: compact ? 12 : 18),
            Text('文章目录', style: label),
            const SizedBox(height: 7),
            InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () async {
                final selected = await pickDirectory(
                  context,
                  widget.tree,
                  current: category,
                  moving: false,
                );
                if (mounted && selected != null) {
                  setState(() => category = selected);
                }
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  prefixIcon: Icon(
                    Icons.folder_open_outlined,
                    size: 19,
                    color: context.tone.mutedFg,
                  ),
                  prefixIconConstraints: BoxConstraints(minWidth: 40),
                  suffixIcon: Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: context.tone.mutedFg,
                  ),
                ),
                child: _folderName(category),
              ),
            ),
          ],
        ),
      ),
      actionsPadding: EdgeInsets.zero,
      actions: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: pad,
            vertical: compact ? 10 : 15,
          ),
          decoration: BoxDecoration(
            color: context.tone.bg,
            border: Border(top: BorderSide(color: context.tone.border)),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  shape: buttonShape,
                  side: BorderSide(color: context.tone.border),
                  backgroundColor: context.tone.panel,
                  foregroundColor: context.tone.fg,
                  minimumSize: const Size(76, 38),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              const SizedBox(width: 10),
              FilledButton(
                style: FilledButton.styleFrom(
                  shape: buttonShape,
                  minimumSize: const Size(88, 38),
                ),
                onPressed: title.isEmpty ? null : submit,
                child: const Text('创建'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
