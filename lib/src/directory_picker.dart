import 'package:flutter/material.dart';
import 'doc.dart';
import 'ui.dart';

Future<String?> pickDirectory(
  BuildContext context,
  DirNode tree, {
  required String current,
  required bool moving,
}) {
  final folders = tree.allDirs.toList();
  String? selected;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: Text(
          moving ? '移动到目录' : '选择文章目录',
          style: sans(size: 15, weight: FontWeight.w600),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        content: SizedBox(
          width: 320,
          height: 320,
          child: ListView.builder(
            itemCount: folders.length,
            itemBuilder: (context, index) {
              final folder = folders[index];
              final root = folder.path.isEmpty;
              final depth = root ? 0 : folder.path.split('/').length;
              final active = folder.path == current;
              final chosen = selected == folder.path;
              return Tooltip(
                message: root ? '根目录' : folder.path,
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  contentPadding: EdgeInsets.only(
                    left: 10 + depth.clamp(0, 5) * 12.0,
                    right: 10,
                  ),
                  minLeadingWidth: 18,
                  horizontalTitleGap: 8,
                  leading: Icon(
                    root ? Icons.home_outlined : Icons.folder_outlined,
                    size: 18,
                  ),
                  title: Text(
                    root ? '根目录' : folder.name,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  enabled: !active,
                  selected: chosen,
                  selectedTileColor: context.tone.selected,
                  trailing: active
                      ? const Text('当前目录')
                      : chosen
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  onTap: active
                      ? null
                      : () => update(() => selected = folder.path),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: selected == null
                ? null
                : () => Navigator.pop(ctx, selected),
            child: Text(moving ? '移动' : '确定'),
          ),
        ],
      ),
    ),
  );
}
