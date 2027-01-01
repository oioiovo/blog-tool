import 'package:flutter/material.dart';

import 'ui.dart';

class TagEditor extends StatelessWidget {
  const TagEditor({
    super.key,
    required this.tags,
    required this.suggestions,
    required this.onChanged,
  });

  final List<String> tags;
  final List<String> Function() suggestions;
  final ValueChanged<List<String>> onChanged;

  Future<void> _add(BuildContext context) async {
    final current = tags.map((tag) => tag.toLowerCase()).toSet();
    final choices = {
      for (final tag in suggestions())
        if (!current.contains(tag.toLowerCase())) tag.toLowerCase(): tag,
    };
    var input = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) {
          final query = input.toLowerCase();
          final matches = choices.entries.where(
            (entry) => entry.key.contains(query),
          );
          final duplicate = current.contains(query);
          void submit() {
            if (input.isNotEmpty && !duplicate) {
              Navigator.pop(ctx, choices[query] ?? input);
            }
          }

          return AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            scrollable: true,
            title: Text('添加标签', style: sans(size: 17, weight: FontWeight.w600)),
            contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            content: SizedBox(
              width: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.label_outline, size: 18),
                      hintText: '搜索已有标签或输入新标签',
                      errorText: duplicate ? '文章已有此标签' : null,
                    ),
                    onChanged: (text) => update(() => input = text.trim()),
                    onSubmitted: (_) => submit(),
                  ),
                  if (matches.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      '已有标签',
                      style: sans(size: 12, color: context.tone.mutedFg),
                    ),
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.28,
                      ),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final item in matches)
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                label: Text(
                                  item.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onPressed: () => Navigator.pop(ctx, item.value),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: input.isEmpty || duplicate ? null : submit,
                child: const Text('添加'),
              ),
            ],
          );
        },
      ),
    );
    if (context.mounted && value != null) onChanged([...tags, value]);
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (index, tag) in tags.indexed)
            InputChip(
              label: Text(tag, overflow: TextOverflow.ellipsis, maxLines: 1),
              labelStyle: sans(size: 13, color: context.tone.primary),
              backgroundColor: context.tone.selected,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
              deleteIcon: const Icon(Icons.close, size: 15),
              deleteIconColor: context.tone.primary,
              deleteButtonTooltipMessage: '移除标签 $tag',
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onDeleted: () => onChanged([...tags]..removeAt(index)),
            ),
          ActionChip(
            avatar: Icon(Icons.add, size: 16, color: context.tone.primary),
            label: const Text('添加标签'),
            labelStyle: sans(size: 13, color: context.tone.primary),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            side: BorderSide(color: context.tone.border),
            onPressed: () => _add(context),
          ),
        ],
      ),
    );
  }
}
