import 'package:flutter/material.dart';

import 'ui.dart';

enum HeaderAction { account, sync, pull, upload, history, publish }

class AdaptiveHeader extends StatelessWidget {
  const AdaptiveHeader({
    super.key,
    required this.root,
    required this.tab,
    required this.onTab,
    required this.onAction,
    required this.busy,
    required this.status,
    required this.changed,
    required this.accountLabel,
  });

  final String root;
  final int tab, changed;
  final bool busy;
  final String? status, accountLabel;
  final ValueChanged<int> onTab;
  final ValueChanged<HeaderAction> onAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final width = box.maxWidth / scale.clamp(1.0, 2.0);
      final wide = width >= 1140;
      final compact = width < 790;
      final small = width < 570;
      final tiny = width < 360;
      final pending = changed > 0 ? '$changed 个文件待发布' : '无待发布文件';
      final sync = busy ? '处理中…' : status;
      final github = accountLabel;
      final ready = status != null && !busy;
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: small
              ? 6
              : compact
              ? 12
              : 18,
          vertical: compact || MediaQuery.sizeOf(context).height < 620 ? 4 : 10,
        ),
        decoration: BoxDecoration(
          color: context.tone.card,
          border: Border(bottom: BorderSide(color: context.tone.border)),
        ),
        child: Row(
          children: [
            if (!small) ...[
              Tooltip(
                message: root,
                child: Image.asset('assets/icon.png', width: 32, height: 32),
              ),
              if (width >= 900) ...[
                const SizedBox(width: 10),
                Text('个人博客', style: sans(size: 17, weight: FontWeight.w600)),
              ],
              SizedBox(width: compact ? 8 : 20),
            ],
            _tab(context, '文章', 0, small),
            _tab(context, '站点配置', 1, small),
            const Spacer(),
            if (github != null && !small)
              if (wide)
                TextButton.icon(
                  onPressed: busy ? null : () => onAction(HeaderAction.account),
                  icon: const Icon(Icons.person_outline, size: 18),
                  label: Text(github),
                )
              else
                IconButton(
                  tooltip: github,
                  onPressed: busy ? null : () => onAction(HeaderAction.account),
                  icon: Icon(
                    github == '连接 GitHub'
                        ? Icons.person_outline
                        : Icons.verified_user_outlined,
                    size: 20,
                  ),
                ),
            if (sync != null) ...[
              if (wide) ...[
                const SizedBox(width: 12),
                Text(sync, style: sans(size: 12, color: context.tone.mutedFg)),
              ],
              if (!tiny)
                IconButton(
                  tooltip: wide ? '同步远端' : '同步远端 · $sync',
                  onPressed: ready ? () => onAction(HeaderAction.sync) : null,
                  icon: Badge(
                    isLabelVisible: !wide && sync.contains('冲突'),
                    child: const Icon(Icons.sync, size: 20),
                  ),
                ),
            ],
            if (status != null || small && github != null)
              PopupMenuButton<HeaderAction>(
                enabled: !busy,
                position: PopupMenuPosition.under,
                tooltip: small ? '更多操作' : '草稿与版本',
                onSelected: onAction,
                itemBuilder: (_) => [
                  if (small && github != null)
                    PopupMenuItem(
                      value: HeaderAction.account,
                      child: Text(github),
                    ),
                  if (status != null) ...[
                    if (tiny)
                      PopupMenuItem(
                        value: HeaderAction.sync,
                        child: Text('同步远端 · $sync'),
                      ),
                    if (small) const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: HeaderAction.pull,
                      child: Text('拉取远端草稿'),
                    ),
                    const PopupMenuItem(
                      value: HeaderAction.upload,
                      child: Text('上传并同步草稿'),
                    ),
                    const PopupMenuItem(
                      value: HeaderAction.history,
                      child: Text('本地版本与恢复'),
                    ),
                  ],
                ],
                icon: compact
                    ? Icon(
                        small ? Icons.more_horiz : Icons.cloud_outlined,
                        size: 20,
                      )
                    : null,
                child: compact
                    ? null
                    : const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.cloud_outlined, size: 18),
                            SizedBox(width: 6),
                            Text('草稿与版本'),
                            Icon(Icons.expand_more, size: 16),
                          ],
                        ),
                      ),
              ),
            if (!compact) ...[
              const SizedBox(width: 8),
              Text(
                pending,
                style: sans(
                  size: 13,
                  color: changed > 0
                      ? context.tone.warning
                      : context.tone.mutedFg,
                ),
              ),
            ],
            SizedBox(width: compact ? 4 : 14),
            Tooltip(
              message: pending,
              child: FilledButton(
                onPressed: ready ? () => onAction(HeaderAction.publish) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: context.tone.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 12 : 18,
                    vertical: 10,
                  ),
                  minimumSize: const Size(56, 36),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!small) ...[
                      const Icon(Icons.cloud_upload_outlined, size: 18),
                      const SizedBox(width: 7),
                    ],
                    const Text('发布'),
                    if (compact && changed > 0 && !tiny)
                      Text(' · ${changed > 99 ? "99+" : changed}'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _tab(BuildContext context, String label, int index, bool iconOnly) {
    final active = tab == index;
    return Semantics(
      selected: active,
      button: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () => onTab(index),
          borderRadius: BorderRadius.circular(7),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: active ? context.tone.selected : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: [
                Icon(
                  index == 0 ? Icons.article_outlined : Icons.tune,
                  size: 19,
                  color: active ? context.tone.primary : context.tone.mutedFg,
                ),
                if (!iconOnly) ...[
                  const SizedBox(width: 7),
                  Text(
                    label,
                    style: sans(
                      size: 14,
                      color: active ? context.tone.primary : context.tone.fg,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
