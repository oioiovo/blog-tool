import 'package:flutter/material.dart';

import 'workspace.dart';

Future<Resolution?> resolveConflict(BuildContext context, Conflict file) async {
  final text = TextEditingController(text: file.local ?? file.remote ?? '');
  final result = await showDialog<Resolution>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      void finish(Choice choice) =>
          Navigator.pop(context, (choice: choice, text: text.text));
      Widget side(String title, String? value, Choice choice) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(value ?? '文件已删除'),
              ),
            ),
            TextButton(
              onPressed: () => finish(choice),
              child: Text(value == null ? '确认删除' : '采用$title'),
            ),
          ],
        ),
      );
      return AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        title: Text(
          '合并冲突 · ${file.path}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 850,
            height: 510,
            child: Column(
              children: [
                if (file.binary)
                  const Text('图片内容不同，下方为文件版本 ID。保留两份时，仅自动更新完全来自远端的文章引用。'),
                Expanded(
                  child: Row(
                    children: [
                      side('本地版本', file.local, Choice.local),
                      const VerticalDivider(width: 28),
                      side('远端版本', file.remote, Choice.remote),
                    ],
                  ),
                ),
                if (file.base != null)
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('共同版本'),
                        content: SingleChildScrollView(
                          child: SelectableText(file.base!),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('查看共同版本'),
                  ),
                if (!file.binary) ...[
                  if (file.path.endsWith('.md') &&
                      file.local != null &&
                      file.remote != null)
                    TextButton(
                      onPressed: () => text.text =
                          '${file.local}\n\n${file.remote!.replaceFirst(RegExp(r"^---\r?\n[\s\S]*?\r?\n---\r?\n"), "")}',
                      child: const Text('保留双方正文，使用本地属性'),
                    ),
                  Expanded(
                    child: TextField(
                      controller: text,
                      expands: true,
                      minLines: null,
                      maxLines: null,
                      decoration: const InputDecoration(
                        labelText: '合并结果（可编辑）',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('暂后处理'),
          ),
          if (file.binary && file.local != null && file.remote != null)
            FilledButton(
              onPressed: () => finish(Choice.both),
              child: const Text('保留本地图，重命名远端图'),
            ),
          if (!file.binary)
            FilledButton(
              onPressed: () => finish(Choice.edit),
              child: const Text('使用合并结果'),
            ),
        ],
      );
    },
  );
  return result;
}

Future<Set<String>?> chooseFiles(BuildContext context, Workspace ws) async {
  final selected = <String>{};
  final dependencies = <String, Set<String>>{};
  final pairs = await ws.renames();
  for (final path in ws.changes) {
    final group = {
      path,
      for (final pair in pairs)
        if (pair.contains(path)) ...pair,
    };
    dependencies[path] = group;
  }
  if (!context.mounted) return null;
  return showDialog<Set<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) {
        return AlertDialog(
          insetPadding: const EdgeInsets.all(12),
          title: const Text('发布到 main'),
          content: SizedBox(
            width: 600,
            height: 410,
            child: ListView(
              children: [
                const Text('推送会触发 GitHub Pages 部署。未选文件继续保留在工作分支。'),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => set(() => selected.addAll(ws.changes)),
                      child: const Text('全选'),
                    ),
                    TextButton(
                      onPressed: () => set(selected.clear),
                      child: const Text('清空'),
                    ),
                    Text('已选 ${selected.length} 项'),
                  ],
                ),
                for (final name in ws.changes)
                  CheckboxListTile(
                    dense: true,
                    value: selected.contains(name),
                    title: Text(name),
                    subtitle: Text(ws.describe(name)),
                    onChanged: (v) => set(() {
                      if (v == true) {
                        selected.addAll(dependencies[name]!);
                      } else {
                        selected.removeAll(dependencies[name]!);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, selected),
              child: const Text('检查并继续'),
            ),
          ],
        );
      },
    ),
  );
}

Future<String?> chooseVersion(
  BuildContext context,
  List<(String, String)> records,
) => showDialog<String>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('本地版本'),
    content: SizedBox(
      width: 580,
      height: 400,
      child: ListView(
        children: [
          for (final item in records)
            ListTile(
              title: Text(item.$2),
              subtitle: Text(item.$1.substring(0, 8)),
              trailing: const Icon(Icons.restore),
              onTap: () => Navigator.pop(context, item.$1),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  ),
);
