import 'dart:convert';
import 'package:flutter/material.dart';
import 'doc.dart';
import 'repo.dart';
import 'ui.dart';
import 'workspace.dart';

Future<bool> openBin(BuildContext context, BlogRepo repo) async {
  final items = repo.trash;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            insetPadding: const EdgeInsets.all(12),
            title: const Text('回收站'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            content: SizedBox(
              width: 480,
              height: 320,
              child: items.isEmpty
                  ? const Center(child: Text('回收站为空'))
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final doc = splitFrontmatter(
                          utf8.decode(item.bytes, allowMalformed: true),
                        );
                        final title = doc.meta['title'] ?? item.slug;
                        final category = doc.meta['dir'] ?? item.dir;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          title: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${category.isEmpty ? '根目录' : category} · ${item.time.toString().substring(0, 16)}\n${item.slug}.md',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sans(size: 11),
                          ),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                tooltip: '恢复文章',
                                icon: const Icon(Icons.restore, size: 19),
                                onPressed: () async {
                                  try {
                                    repo.restoreTrash(item);
                                    Navigator.pop(ctx, true);
                                  } catch (e) {
                                    await showDialog<void>(
                                      context: ctx,
                                      builder: (c) => AlertDialog(
                                        content: Text('无法恢复：$e'),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(c),
                                            child: const Text('关闭'),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: '永久删除',
                                icon: Icon(
                                  Icons.delete_forever_outlined,
                                  size: 19,
                                  color: context.tone.danger,
                                ),
                                onPressed: () async {
                                  if (await confirmDialog(
                                        ctx,
                                        '永久删除《$title》的回收站副本及关联的本地自动草稿？此操作无法撤销。',
                                        action: '永久删除',
                                      ) &&
                                      ctx.mounted) {
                                    try {
                                      repo.purgeTrash(item);
                                      update(() => items.remove(item));
                                    } catch (e) {
                                      showToast(ctx, '删除失败：$e');
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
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
        ),
      ) ??
      false;
}

Future<String?> postVersionDialog(
  BuildContext context,
  Workspace workspace,
  String path,
) async {
  final entries = await workspace.postHistory(path);
  if (!context.mounted) return null;
  if (entries.isEmpty) {
    showToast(context, '这篇文章还没有历史版本');
    return null;
  }
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('文章历史'),
      insetPadding: const EdgeInsets.all(12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      content: SizedBox(
        width: 500,
        height: 320,
        child: ListView(
          children: [
            for (final (ref, label) in entries)
              ListTile(
                title: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: sans(size: 13),
                ),
                subtitle: Text(ref.substring(0, 8), style: mono(size: 11)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  try {
                    final raw = await workspace.postVersion(path, ref);
                    if (!ctx.mounted) return;
                    final confirmed = await showDialog<bool>(
                      context: ctx,
                      builder: (c) => AlertDialog(
                        title: const Text('版本预览'),
                        insetPadding: const EdgeInsets.all(12),
                        content: SizedBox(
                          width: 620,
                          height: 390,
                          child: SingleChildScrollView(
                            child: SelectableText(raw, style: mono(size: 13)),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('返回'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('仅恢复此文章'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true && ctx.mounted) {
                      Navigator.pop(ctx, ref);
                    }
                  } catch (e) {
                    if (ctx.mounted) showToast(ctx, '读取失败：$e');
                  }
                },
              ),
          ],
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
