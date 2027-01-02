import 'package:flutter/material.dart';
import 'ui.dart';

typedef Heading = ({int level, int offset, String label});

List<Heading> headings(String source) {
  final entries = <Heading>[];
  final marker = RegExp(r'^ {0,3}(`{3,}|~{3,})');
  final heading = RegExp(r'^ {0,3}(#{1,6})[ \t]+(.+?)\s*$');
  String? fence;
  int offset = 0;
  for (final line in source.split('\n')) {
    final block = marker.firstMatch(line)?[1];
    if (fence != null) {
      if (block != null && block.startsWith(fence) && line.trim() == block) {
        fence = null;
      }
    } else if (block != null) {
      fence = block;
    } else {
      final match = heading.firstMatch(line);
      if (match != null) {
        entries.add((
          level: match[1]!.length,
          offset: offset,
          label: match[2]!.replaceFirst(RegExp(r'\s+#+$'), '').trim(),
        ));
      }
    }
    offset += line.length + 1;
  }
  return entries;
}

Future<int?> showOutline(BuildContext context, String source) {
  final entries = headings(source);
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: const Text('文章大纲'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      content: SizedBox(
        width: 380,
        height: 320,
        child: entries.isEmpty
            ? const Center(child: Text('使用 # 或 ## 添加标题'))
            : ListView.builder(
                itemCount: entries.length,
                itemBuilder: (_, i) {
                  final h = entries[i];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.only(
                      left: 12 + (h.level - 1) * 12.0,
                      right: 10,
                    ),
                    leading: Text(
                      'H${h.level}',
                      style: sans(size: 11, color: context.tone.primary),
                    ),
                    minLeadingWidth: 20,
                    horizontalTitleGap: 8,
                    title: Text(
                      h.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(ctx, h.offset),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
