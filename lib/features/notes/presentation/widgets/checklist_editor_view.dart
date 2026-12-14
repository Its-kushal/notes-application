import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/spacing.dart';
import '../../../../core/utils/search_match_utils.dart';
import '../../domain/checklist_item.dart';

/// Snapshot of which checklist item is focused or selected.
class ChecklistFocusSnapshot {
  final String itemId;
  final TextSelection selection;
  final bool hasFocus;

  const ChecklistFocusSnapshot({
    required this.itemId,
    required this.selection,
    required this.hasFocus,
  });
}

/// Bridge controller allowing [NoteEditorScreen] to scroll to, select, focus,
/// and snapshot individual checklist items inside [ChecklistEditorView].
class ChecklistEditorController {
  _ChecklistEditorViewState? _state;

  void _attach(_ChecklistEditorViewState state) {
    _state = state;
  }

  void _detach(_ChecklistEditorViewState state) {
    if (_state == state) {
      _state = null;
    }
  }

  Future<bool> scrollToItem(
    String itemId, {
    double alignment = 0.25,
  }) async {
    return await _state?.scrollToItem(itemId, alignment: alignment) ?? false;
  }

  void setItemSelection(String itemId, TextSelection selection) {
    _state?.setItemSelection(itemId, selection);
  }

  void requestItemFocus(String itemId) {
    _state?.requestItemFocus(itemId);
  }

  ChecklistFocusSnapshot? captureActiveItemState({String? fallbackItemId}) {
    return _state?.captureActiveItemState(fallbackItemId: fallbackItemId);
  }
}

/// Interactive checklist editor component with check, edit, delete, and reorder.
class ChecklistEditorView extends StatefulWidget {
  final List<ChecklistItem> items;
  final void Function(String id, {String? text, bool? isChecked}) onItemChanged;
  final void Function(int afterIndex) onItemAdded;
  final void Function(String id) onItemDeleted;
  final void Function(int oldIndex, int newIndex) onItemReordered;
  final String? highlightQuery;
  final ChecklistEditorController? controller;
  final VoidCallback? onFocusOrSelectionChanged;

  const ChecklistEditorView({
    super.key,
    required this.items,
    required this.onItemChanged,
    required this.onItemAdded,
    required this.onItemDeleted,
    required this.onItemReordered,
    this.highlightQuery,
    this.controller,
    this.onFocusOrSelectionChanged,
  });

  @override
  State<ChecklistEditorView> createState() => _ChecklistEditorViewState();
}

class _ChecklistEditorViewState extends State<ChecklistEditorView> {
  final Map<String, SearchHighlightController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};
  final Map<String, GlobalKey> _itemKeys = {};
  String? _lastFocusedItemId;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
    _syncControllers();
  }

  @override
  void didUpdateWidget(ChecklistEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    _syncControllers();
  }

  void _syncControllers() {
    final activeIds = widget.items.map((i) => i.id).toSet();

    // Clean up removed items
    _controllers.removeWhere((id, controller) {
      if (!activeIds.contains(id)) {
        controller.dispose();
        return true;
      }
      return false;
    });

    _focusNodes.removeWhere((id, node) {
      if (!activeIds.contains(id)) {
        node.dispose();
        return true;
      }
      return false;
    });

    _itemKeys.removeWhere((id, _) => !activeIds.contains(id));

    if (_lastFocusedItemId != null && !activeIds.contains(_lastFocusedItemId)) {
      _lastFocusedItemId = null;
    }

    // Create or update controllers
    for (final item in widget.items) {
      _itemKeys.putIfAbsent(item.id, () => GlobalKey());

      if (!_controllers.containsKey(item.id)) {
        final ctrl = SearchHighlightController(
          text: item.text,
          highlightQuery: widget.highlightQuery,
        );
        final node = FocusNode();
        node.addListener(() {
          if (node.hasFocus) {
            _lastFocusedItemId = item.id;
          }
          widget.onFocusOrSelectionChanged?.call();
        });
        _controllers[item.id] = ctrl;
        _focusNodes[item.id] = node;
      } else {
        final ctrl = _controllers[item.id]!;
        ctrl.highlightQuery = widget.highlightQuery;
        if (ctrl.text != item.text) {
          final oldPos = ctrl.selection;
          ctrl.text = item.text;
          final clampedBase = oldPos.baseOffset.clamp(0, item.text.length);
          final clampedExtent = oldPos.extentOffset.clamp(0, item.text.length);
          ctrl.selection = TextSelection(
            baseOffset: clampedBase,
            extentOffset: clampedExtent,
          );
        }
      }
    }
  }

  Future<bool> scrollToItem(String itemId, {double alignment = 0.25}) async {
    final itemContext = _itemKeys[itemId]?.currentContext;
    if (itemContext == null) return false;
    await Scrollable.ensureVisible(
      itemContext,
      alignment: alignment,
      duration: Duration.zero,
    );
    return true;
  }

  void setItemSelection(String itemId, TextSelection selection) {
    final ctrl = _controllers[itemId];
    if (ctrl == null) return;
    final len = ctrl.text.length;
    ctrl.selection = TextSelection(
      baseOffset: selection.baseOffset.clamp(0, len),
      extentOffset: selection.extentOffset.clamp(0, len),
    );
    _lastFocusedItemId = itemId;
  }

  void requestItemFocus(String itemId) {
    final node = _focusNodes[itemId];
    if (node == null) return;
    _lastFocusedItemId = itemId;
    node.requestFocus();
  }

  ChecklistFocusSnapshot? captureActiveItemState({String? fallbackItemId}) {
    for (final entry in _focusNodes.entries) {
      if (entry.value.hasFocus) {
        final ctrl = _controllers[entry.key];
        return ChecklistFocusSnapshot(
          itemId: entry.key,
          selection: ctrl?.selection ?? const TextSelection.collapsed(offset: 0),
          hasFocus: true,
        );
      }
    }
    final targetId = fallbackItemId ?? _lastFocusedItemId;
    if (targetId != null && _controllers.containsKey(targetId)) {
      return ChecklistFocusSnapshot(
        itemId: targetId,
        selection: _controllers[targetId]!.selection,
        hasFocus: false,
      );
    }
    return null;
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: widget.items.length,
          // ignore: deprecated_member_use
          onReorder: widget.onItemReordered,
          buildDefaultDragHandles: false,
          itemBuilder: (context, index) {
            final item = widget.items[index];
            final controller =
                _controllers[item.id] ??
                SearchHighlightController(
                  text: item.text,
                  highlightQuery: widget.highlightQuery,
                );
            final focusNode = _focusNodes[item.id] ?? FocusNode();
            final itemKey = _itemKeys[item.id];

            return Container(
              key: ValueKey(item.id),
              padding: const EdgeInsets.symmetric(vertical: 2.0),
              child: Row(
                key: itemKey,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Drag Handle for Reorder
                  ReorderableDragStartListener(
                    index: index,
                    child: Semantics(
                      label: 'Reorder item ${index + 1}',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: Icon(
                          Icons.drag_indicator,
                          size: 20,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Checkbox
                  Semantics(
                    label: item.isChecked
                        ? 'Mark item as uncompleted'
                        : 'Mark item as completed',
                    child: Checkbox(
                      value: item.isChecked,
                      activeColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      onChanged: (val) {
                        widget.onItemChanged(item.id, isChecked: val ?? false);
                      },
                    ),
                  ),
                  // Item Text Input
                  Expanded(
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      style: textTheme.bodyLarge?.copyWith(
                        decoration: item.isChecked
                            ? TextDecoration.lineThrough
                            : null,
                        color: item.isChecked
                            ? theme.colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              )
                            : theme.colorScheme.onSurface,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'List item',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 8),
                      ),
                      textInputAction: TextInputAction.next,
                      onChanged: (val) {
                        widget.onItemChanged(item.id, text: val);
                      },
                      onSubmitted: (_) {
                        widget.onItemAdded(index);
                      },
                    ),
                  ),
                  // Delete Button
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.6,
                    ),
                    tooltip: 'Delete item',
                    onPressed: () {
                      widget.onItemDeleted(item.id);
                    },
                  ),
                ],
              ),
            );
          },
        ),
        // Add new item button
        InkWell(
          onTap: () {
            widget.onItemAdded(
              widget.items.isEmpty ? 0 : widget.items.length - 1,
            );
          },
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppSpacing.sm,
              horizontal: AppSpacing.xs,
            ),
            child: Row(
              children: [
                const Icon(Icons.add, size: 20, color: AppColors.primary),
                AppSpacing.hGapSm,
                Text(
                  'List item',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
