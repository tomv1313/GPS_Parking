import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Spotify-style press-and-hold & drag-handle reorderable checklist card.
///
/// Users can either:
/// 1. Press and hold anywhere on a row to slide it up or down, OR
/// 2. Grab the right-side Spotify-style drag handle (`Icons.drag_handle_rounded`)
///    to start dragging immediately with zero delay.
class BaquiaReorderableChecklistCard<T> extends StatelessWidget {
  const BaquiaReorderableChecklistCard({
    super.key,
    required this.title,
    required this.items,
    required this.itemIdBuilder,
    required this.labelBuilder,
    required this.isChecked,
    required this.onToggle,
    required this.onReorder,
    this.subtitle,
    this.leadingBuilder,
    this.dragHandleTooltip,
    this.resetButtonLabel,
    this.onResetOrder,
    this.resetButtonKey,
    this.itemKeyPrefix = 'reorderable-item',
  });

  final String title;
  final String? subtitle;
  final List<T> items;
  final String Function(T item) itemIdBuilder;
  final String Function(T item) labelBuilder;
  final bool Function(T item) isChecked;
  final void Function(T item, bool checked) onToggle;
  final void Function(int oldIndex, int newIndex) onReorder;
  final Widget Function(BuildContext context, T item)? leadingBuilder;
  final String? dragHandleTooltip;
  final String? resetButtonLabel;
  final VoidCallback? onResetOrder;
  final Key? resetButtonKey;
  final String itemKeyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.layers_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorderStart: (_) => HapticFeedback.mediumImpact(),
            onReorderItem: (oldIndex, newIndex) {
              HapticFeedback.selectionClick();
              onReorder(oldIndex, newIndex);
            },
            proxyDecorator: (child, index, animation) {
              final curved = CurvedAnimation(
                parent: animation,
                curve: Curves.easeInOut,
              );
              return AnimatedBuilder(
                animation: curved,
                builder: (context, inner) {
                  return Material(
                    elevation: 6.0 * curved.value + 1.0,
                    color: scheme.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: scheme.primary.withValues(alpha: 0.7),
                        width: 1.5,
                      ),
                    ),
                    child: inner,
                  );
                },
                child: child,
              );
            },
            itemBuilder: (context, index) {
              final item = items[index];
              final id = itemIdBuilder(item);
              final checked = isChecked(item);
              final label = labelBuilder(item);

              return ReorderableDelayedDragStartListener(
                key: ValueKey('$itemKeyPrefix-$id'),
                index: index,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 6, right: 8),
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            key: ValueKey('$itemKeyPrefix-check-$id'),
                            value: checked,
                            onChanged: (v) => onToggle(item, v ?? false),
                          ),
                          if (leadingBuilder != null) ...[
                            leadingBuilder!(context, item),
                            const SizedBox(width: 4),
                          ],
                        ],
                      ),
                      title: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight:
                              checked ? FontWeight.w600 : FontWeight.w400,
                          color: checked
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => onToggle(item, !checked),
                      trailing: ReorderableDragStartListener(
                        index: index,
                        child: Tooltip(
                          message: dragHandleTooltip ?? '',
                          child: Padding(
                            key: ValueKey('$itemKeyPrefix-drag-$id'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            child: Icon(
                              Icons.drag_handle_rounded,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (onResetOrder != null && resetButtonLabel != null) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: resetButtonKey,
                  onPressed: onResetOrder,
                  icon: const Icon(Icons.restart_alt_rounded, size: 17),
                  label: Text(resetButtonLabel!),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
