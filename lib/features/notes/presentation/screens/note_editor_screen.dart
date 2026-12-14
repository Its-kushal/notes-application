import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/crypto/security_window_service.dart';
import '../../../../core/services/editor_session_service.dart';
import '../../../../core/theme/spacing.dart';
import '../../../../core/utils/search_match_utils.dart';
import '../../../../core/widgets/shared_widgets.dart';
import '../../../../l10n/l10n_extension.dart';
import '../../../export/export_service.dart';
import '../../../locked_notes/presentation/controllers/vault_providers.dart';
import '../../../locked_notes/presentation/screens/vault_unlock_screen.dart';
import '../../../settings/presentation/controllers/settings_provider.dart';
import '../../domain/note.dart';
import '../../domain/note_restore_state.dart';
import '../controllers/notes_providers.dart';
import '../widgets/checklist_editor_view.dart';

class NoteEditorScreen extends ConsumerStatefulWidget {
  final Note note;
  final String? initialSearchQuery;
  final NoteRestoreState? initialRestoreState;

  const NoteEditorScreen({
    super.key,
    required this.note,
    this.initialSearchQuery,
    this.initialRestoreState,
  });

  @override
  ConsumerState<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends ConsumerState<NoteEditorScreen>
    with WidgetsBindingObserver {
  late final SearchHighlightController _titleController;
  late final SearchHighlightController _bodyController;
  final FocusNode _titleFocusNode = FocusNode();
  final FocusNode _bodyFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final ChecklistEditorController _checklistController =
      ChecklistEditorController();
  final GlobalKey _scrollContentKey = GlobalKey();
  final GlobalKey _bodyFieldKey = GlobalKey();

  String? _activeHighlightQuery;
  NoteRestoreState? _inMemorySnapshot;
  bool _wasVaultLocked = false;
  bool _isAppInBackground = false;
  bool _suppressSessionSync = false;
  NoteEditorFieldTarget? _lastActiveField;
  String? _lastActiveChecklistItemId;
  Timer? _sessionSyncTimer;
  EditorSessionService? _sessionService;

  static String? _normalizeSearchQuery(String? query) {
    if (query == null) return null;
    final trimmed = query.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeHighlightQuery = _normalizeSearchQuery(widget.initialSearchQuery);
    _titleController = SearchHighlightController(
      text: widget.note.title,
      highlightQuery: _activeHighlightQuery,
    );
    _bodyController = SearchHighlightController(
      text: widget.note.body,
      highlightQuery: _activeHighlightQuery,
    );
    if (widget.note.isLocked) {
      SecurityWindowService.enableSecure();
    }

    _titleFocusNode.addListener(_onTitleFocusChanged);
    _bodyFocusNode.addListener(_onBodyFocusChanged);
    _titleController.addListener(_onSelectionOrTextChanged);
    _bodyController.addListener(_onSelectionOrTextChanged);
    _scrollController.addListener(_scheduleSessionSync);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final restore = widget.initialRestoreState;
      if (restore != null) {
        _applyRestoreState(restore);
      } else if (_activeHighlightQuery != null) {
        _jumpToFirstSearchMatch(_activeHighlightQuery!);
      }
      _syncRestoreStateNow();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = ref.read(editorSessionServiceProvider);
    if (_sessionService != service) {
      _sessionService?.unregisterActiveEditorFlush(_flushOnPauseOrLock);
      _sessionService = service;
      _sessionService?.registerActiveEditorFlush(_flushOnPauseOrLock);
    }
  }

  void _onTitleFocusChanged() {
    if (_titleFocusNode.hasFocus) {
      _lastActiveField = NoteEditorFieldTarget.title;
    }
    _scheduleSessionSync();
  }

  void _onBodyFocusChanged() {
    if (_bodyFocusNode.hasFocus) {
      _lastActiveField = NoteEditorFieldTarget.body;
    }
    _scheduleSessionSync();
  }

  void _onSelectionOrTextChanged() {
    if (_titleFocusNode.hasFocus) {
      _lastActiveField = NoteEditorFieldTarget.title;
    } else if (_bodyFocusNode.hasFocus) {
      _lastActiveField = NoteEditorFieldTarget.body;
    }
    _scheduleSessionSync();
  }

  void _scheduleSessionSync() {
    if (_suppressSessionSync) return;
    _sessionSyncTimer?.cancel();
    _sessionSyncTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted && !_suppressSessionSync) {
        _syncRestoreStateNow();
      }
    });
  }

  void _syncRestoreStateNow() {
    if (_suppressSessionSync || _wasVaultLocked) return;
    _sessionService?.setActiveNoteRestoreState(_captureCurrentState());
  }

  void _clearActiveSessionState() {
    _suppressSessionSync = true;
    _sessionSyncTimer?.cancel();
    _inMemorySnapshot = null;
    _sessionService?.unregisterActiveEditorFlush(_flushOnPauseOrLock);
    _sessionService?.setActiveNoteRestoreState(null);
  }

  void _clearSearchHighlights() {
    if (_activeHighlightQuery == null) return;
    setState(() {
      _activeHighlightQuery = null;
    });
    _titleController.clearHighlight();
    _bodyController.clearHighlight();
  }

  NoteRestoreState _captureCurrentState() {
    final scrollOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    final notifier = ref.read(noteEditorProvider(widget.note));

    NoteEditorFieldTarget? target;
    String? checklistItemId;
    int selectionBase = -1;
    int selectionExtent = -1;
    bool wasEditing = false;

    if (_titleFocusNode.hasFocus) {
      target = NoteEditorFieldTarget.title;
      selectionBase = _titleController.selection.baseOffset;
      selectionExtent = _titleController.selection.extentOffset;
      wasEditing = true;
    } else if (_bodyFocusNode.hasFocus) {
      target = NoteEditorFieldTarget.body;
      selectionBase = _bodyController.selection.baseOffset;
      selectionExtent = _bodyController.selection.extentOffset;
      wasEditing = true;
    } else if (notifier.note.isChecklistMode) {
      final snap = _checklistController.captureActiveItemState(
        fallbackItemId: _lastActiveChecklistItemId,
      );
      if (snap != null) {
        target = NoteEditorFieldTarget.checklistItem;
        checklistItemId = snap.itemId;
        selectionBase = snap.selection.baseOffset;
        selectionExtent = snap.selection.extentOffset;
        wasEditing = snap.hasFocus;
      }
    } else if (_lastActiveField == NoteEditorFieldTarget.title) {
      target = NoteEditorFieldTarget.title;
      selectionBase = _titleController.selection.baseOffset;
      selectionExtent = _titleController.selection.extentOffset;
    } else if (_lastActiveField == NoteEditorFieldTarget.body) {
      target = NoteEditorFieldTarget.body;
      selectionBase = _bodyController.selection.baseOffset;
      selectionExtent = _bodyController.selection.extentOffset;
    }

    return NoteRestoreState(
      noteId: widget.note.id,
      isLocked: widget.note.isLocked,
      scrollOffset: scrollOffset,
      focusedTarget: target,
      checklistItemId: checklistItemId,
      selectionBase: selectionBase,
      selectionExtent: selectionExtent,
      wasEditing: wasEditing,
    );
  }

  Future<void> _applyRestoreState(NoteRestoreState restore) async {
    if (!mounted) return;

    if (_scrollController.hasClients) {
      final maxExtent = _scrollController.position.maxScrollExtent;
      final clampedOffset = restore.scrollOffset.clamp(0.0, maxExtent);
      if ((_scrollController.offset - clampedOffset).abs() > 0.5) {
        _scrollController.jumpTo(clampedOffset);
      }
    }

    if (restore.focusedTarget == NoteEditorFieldTarget.title) {
      _lastActiveField = NoteEditorFieldTarget.title;
      if (restore.selectionBase >= 0) {
        final len = _titleController.text.length;
        _titleController.selection = TextSelection(
          baseOffset: restore.selectionBase.clamp(0, len),
          extentOffset: (restore.selectionExtent >= 0
                  ? restore.selectionExtent
                  : restore.selectionBase)
              .clamp(0, len),
        );
      }
      if (restore.wasEditing) {
        _titleFocusNode.requestFocus();
      }
    } else if (restore.focusedTarget == NoteEditorFieldTarget.body) {
      _lastActiveField = NoteEditorFieldTarget.body;
      if (restore.selectionBase >= 0) {
        final len = _bodyController.text.length;
        _bodyController.selection = TextSelection(
          baseOffset: restore.selectionBase.clamp(0, len),
          extentOffset: (restore.selectionExtent >= 0
                  ? restore.selectionExtent
                  : restore.selectionBase)
              .clamp(0, len),
        );
      }
      if (restore.wasEditing) {
        _bodyFocusNode.requestFocus();
      }
    } else if (restore.focusedTarget == NoteEditorFieldTarget.checklistItem &&
        restore.checklistItemId != null) {
      final itemId = restore.checklistItemId!;
      _lastActiveField = NoteEditorFieldTarget.checklistItem;
      _lastActiveChecklistItemId = itemId;
      if (restore.selectionBase >= 0) {
        _checklistController.setItemSelection(
          itemId,
          TextSelection(
            baseOffset: restore.selectionBase,
            extentOffset: restore.selectionExtent >= 0
                ? restore.selectionExtent
                : restore.selectionBase,
          ),
        );
      }
      if (restore.wasEditing) {
        _checklistController.requestItemFocus(itemId);
      }
    }
  }

  Future<void> _jumpToFirstSearchMatch(String query) async {
    if (!mounted) return;
    final notifier = ref.read(noteEditorProvider(widget.note));

    if (notifier.note.isChecklistMode) {
      for (final item in notifier.checklistItems) {
        final matches = findSearchMatchRanges(item.text, query);
        if (matches.isNotEmpty) {
          final first = matches.first;
          await _checklistController.scrollToItem(item.id, alignment: 0.25);
          if (!mounted) return;
          _checklistController.setItemSelection(
            item.id,
            TextSelection.collapsed(offset: first.start),
          );
          _lastActiveField = NoteEditorFieldTarget.checklistItem;
          _lastActiveChecklistItemId = item.id;
          return;
        }
      }
    } else {
      final bodyMatches = findSearchMatchRanges(_bodyController.text, query);
      if (bodyMatches.isNotEmpty) {
        final first = bodyMatches.first;
        _scrollToBodyOffset(first.start);
        _bodyController.selection = TextSelection.collapsed(offset: first.start);
        _lastActiveField = NoteEditorFieldTarget.body;
        return;
      }
    }

    final titleMatches = findSearchMatchRanges(_titleController.text, query);
    if (titleMatches.isNotEmpty) {
      final first = titleMatches.first;
      _titleController.selection = TextSelection.collapsed(offset: first.start);
      _lastActiveField = NoteEditorFieldTarget.title;
    }
  }

  void _scrollToBodyOffset(int charOffset) {
    if (!_scrollController.hasClients) return;
    final bodyBox =
        _bodyFieldKey.currentContext?.findRenderObject() as RenderBox?;
    final contentBox =
        _scrollContentKey.currentContext?.findRenderObject() as RenderBox?;
    if (bodyBox == null || contentBox == null) return;

    final bodyTopInScroll = bodyBox
        .localToGlobal(Offset.zero, ancestor: contentBox)
        .dy;
    final textStyle = Theme.of(context).textTheme.bodyLarge;
    final painter = TextPainter(
      text: TextSpan(text: _bodyController.text, style: textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: bodyBox.size.width);

    final caretOffset = painter.getOffsetForCaret(
      TextPosition(offset: charOffset.clamp(0, _bodyController.text.length)),
      Rect.zero,
    );
    painter.dispose();

    final viewportHeight = _scrollController.position.viewportDimension;
    final rawTarget = bodyTopInScroll + caretOffset.dy - viewportHeight * 0.25;
    final clampedTarget = rawTarget.clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.jumpTo(clampedTarget);
  }

  void _flushOnPauseOrLock() {
    if (!mounted) return;
    final vaultUnlocked =
        !widget.note.isLocked || ref.read(vaultProvider).isUnlocked;
    if (vaultUnlocked) {
      _inMemorySnapshot = _captureCurrentState();
      _sessionService?.setActiveNoteRestoreState(_inMemorySnapshot);
    }
    // Flush autosave immediately when app loses focus or before vault lock clears key.
    ref.read(noteEditorProvider(widget.note)).saveImmediately();
    ref.read(notesListProvider).loadNotes();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _isAppInBackground = true;
      _flushOnPauseOrLock();
    } else if (state == AppLifecycleState.resumed) {
      _isAppInBackground = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionSyncTimer?.cancel();
    _sessionService?.unregisterActiveEditorFlush(_flushOnPauseOrLock);
    if (!_isAppInBackground && !_suppressSessionSync) {
      _sessionService?.setActiveNoteRestoreState(null);
    }
    _titleFocusNode.removeListener(_onTitleFocusChanged);
    _bodyFocusNode.removeListener(_onBodyFocusChanged);
    _titleController.removeListener(_onSelectionOrTextChanged);
    _bodyController.removeListener(_onSelectionOrTextChanged);
    _scrollController.removeListener(_scheduleSessionSync);
    _titleFocusNode.dispose();
    _bodyFocusNode.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    _scrollController.dispose();
    if (widget.note.isLocked) {
      SecurityWindowService.disableSecure();
    }
    super.dispose();
  }

  void _onBack(BuildContext context) async {
    _clearActiveSessionState();
    // Flush autosave before navigating back
    await ref.read(noteEditorProvider(widget.note)).saveImmediately();
    await ref.read(notesListProvider).loadNotes();
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  String _formatLastEdited(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    return DateFormat('MMM d, h:mm a').format(date);
  }

  void _showFolderPicker(BuildContext context, NoteEditorNotifier notifier) {
    final folders = ref.read(notesListProvider).folders;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusLg),
        ),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: Text(
                    'Move to folder',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
                if (folders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      'No folders created yet',
                      style: Theme.of(ctx).textTheme.bodyMedium,
                    ),
                  )
                else
                  ...folders.map(
                    (folder) => ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(folder.name),
                      selected: notifier.note.folderId == folder.id,
                      onTap: () {
                        notifier.setFolder(folder.id);
                        Navigator.of(ctx).pop();
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showExportModal(BuildContext context, Note note) {
    final settings = ref.read(settingsProvider).settings;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusLg),
        ),
      ),
      builder: (ctx) {
        final l10n = contextL10n(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: Text(
                    l10n.exportNoteTitle,
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: Text(l10n.shareTextFile),
                  subtitle: Text(l10n.shareTextFileSubtitle),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    try {
                      await ExportService.shareNote(
                        note,
                        showTimestamps: settings.showTimestamps,
                      );
                    } catch (_) {
                      if (context.mounted) {
                        AppSnackBar.show(
                          context,
                          message: l10n.failedToShareNote,
                        );
                      }
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.save_alt_outlined),
                  title: Text(l10n.saveToDevice),
                  subtitle: Text(l10n.saveToDeviceSubtitle),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    try {
                      final path = await ExportService.saveToDevice(
                        note,
                        showTimestamps: settings.showTimestamps,
                      );
                      if (context.mounted && path != null) {
                        AppSnackBar.show(
                          context,
                          message: l10n.noteSavedSuccessfully,
                        );
                      }
                    } catch (_) {
                      if (context.mounted) {
                        AppSnackBar.show(
                          context,
                          message: l10n.failedToSaveNote,
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vaultNotifier = ref.watch(vaultProvider);
    final l10n = contextL10n(context);
    final isVaultLocked = widget.note.isLocked && !vaultNotifier.isUnlocked;

    if (isVaultLocked && !_wasVaultLocked) {
      _inMemorySnapshot ??= _captureCurrentState();
      _sessionService?.setActiveNoteRestoreState(_inMemorySnapshot);
    } else if (!isVaultLocked && _wasVaultLocked) {
      final snapshot = _inMemorySnapshot;
      _inMemorySnapshot = null;
      if (snapshot != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _applyRestoreState(snapshot);
          }
        });
      }
    }
    _wasVaultLocked = isVaultLocked;

    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final notifier = ref.watch(noteEditorProvider(widget.note));
    final settings = ref.watch(settingsProvider).settings;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (isVaultLocked) {
          _clearActiveSessionState();
          context.go('/');
        } else {
          _onBack(context);
        }
      },
      child: Stack(
        children: [
          FocusScope(
            canRequestFocus: !isVaultLocked,
            child: ExcludeSemantics(
              excluding: isVaultLocked,
              child: Scaffold(
                appBar: AppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => _onBack(context),
                    tooltip: l10n.back,
                  ),
                  actions: [
                    // Mode toggle: Checklist <-> Plain text
                    IconButton(
                      icon: Icon(
                        notifier.note.isChecklistMode
                            ? Icons.notes_outlined
                            : Icons.checklist_outlined,
                      ),
                      tooltip: notifier.note.isChecklistMode
                          ? l10n.switchToText
                          : l10n.switchToChecklist,
                      onPressed: () {
                        _clearSearchHighlights();
                        notifier.toggleChecklistMode();
                        if (!notifier.note.isChecklistMode) {
                          _bodyController.text = notifier.note.body;
                        }
                      },
                    ),
                    if (!notifier.note.isLocked) ...[
                      IconButton(
                        icon: Icon(
                          notifier.note.isPinned
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                        ),
                        color: notifier.note.isPinned
                            ? AppColors.primary
                            : null,
                        tooltip: notifier.note.isPinned ? l10n.unpin : l10n.pin,
                        onPressed: () => notifier.togglePin(),
                      ),
                      IconButton(
                        icon: const Icon(Icons.folder_outlined),
                        tooltip: l10n.moveToFolder,
                        onPressed: () => _showFolderPicker(context, notifier),
                      ),
                      IconButton(
                        icon: Icon(
                          notifier.note.isArchived
                              ? Icons.unarchive_outlined
                              : Icons.archive_outlined,
                        ),
                        tooltip: notifier.note.isArchived
                            ? l10n.unarchive
                            : l10n.archive,
                        onPressed: () async {
                          if (notifier.note.isArchived) {
                            await ref
                                .read(notesListProvider)
                                .unarchiveNote(widget.note.id);
                            if (context.mounted) {
                              _clearActiveSessionState();
                              Navigator.of(context).pop();
                              AppSnackBar.show(
                                context,
                                message: l10n.noteUnarchived,
                                actionLabel: l10n.undo,
                                onAction: () => ref
                                    .read(notesListProvider)
                                    .archiveNote(widget.note.id),
                              );
                            }
                          } else {
                            await ref
                                .read(notesListProvider)
                                .archiveNote(widget.note.id);
                            if (context.mounted) {
                              _clearActiveSessionState();
                              Navigator.of(context).pop();
                              AppSnackBar.show(
                                context,
                                message: l10n.noteArchived,
                                actionLabel: l10n.undo,
                                onAction: () => ref
                                    .read(notesListProvider)
                                    .unarchiveNote(widget.note.id),
                              );
                            }
                          }
                        },
                      ),
                      PopupMenuButton<int>(
                        icon: const Icon(Icons.palette_outlined),
                        tooltip: l10n.colorLabel,
                        onSelected: (colorIndex) =>
                            notifier.setColorLabel(colorIndex),
                        itemBuilder: (context) {
                          return List.generate(
                            AppColors.noteLabelColors.length,
                            (i) {
                              final color = AppColors.noteLabelColors[i];
                              final labelName = AppColors.noteLabelNames[i];
                              return PopupMenuItem<int>(
                                value: i,
                                child: Semantics(
                                  label: 'Color label: $labelName',
                                  child: Row(
                                    children: [
                                      Container(
                                        width: AppSpacing.xl,
                                        height: AppSpacing.xl,
                                        decoration: BoxDecoration(
                                          color: i == 0
                                              ? AppColors.transparent
                                              : color,
                                          border: Border.all(
                                            color: AppColors.lightBorder,
                                            width: 1.5,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      AppSpacing.hGapMd,
                                      Text(labelName),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: l10n.moveToTrash,
                        onPressed: () async {
                          if (notifier.isEmptyContent) {
                            await ref
                                .read(notesRepositoryProvider)
                                .deleteNotePermanently(widget.note.id);
                            await ref.read(notesListProvider).loadNotes();
                            if (context.mounted) {
                              _clearActiveSessionState();
                              Navigator.of(context).pop();
                            }
                            return;
                          }
                          await ref
                              .read(notesListProvider)
                              .trashNote(widget.note.id);
                          if (context.mounted) {
                            _clearActiveSessionState();
                            Navigator.of(context).pop();
                            AppSnackBar.show(
                              context,
                              message: l10n.noteMovedToTrash,
                              actionLabel: l10n.undo,
                              onAction: () => ref
                                  .read(notesListProvider)
                                  .restoreNote(widget.note.id),
                            );
                          }
                        },
                      ),
                    ],
                    // Overflow Menu
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      tooltip: l10n.moreOptions,
                      onSelected: (val) async {
                        if (val == 'export') {
                          if (notifier.note.isLocked) return;
                          _showExportModal(context, notifier.note);
                        } else if (val == 'lock') {
                          await _handleLockNote(context, notifier);
                        } else if (val == 'unlock') {
                          await _handleUnlockNote(context);
                        } else if (val == 'delete_locked') {
                          _handleDeleteLockedNote(context);
                        }
                      },
                      itemBuilder: (ctx) {
                        if (notifier.note.isLocked) {
                          return [
                            PopupMenuItem(
                              value: 'unlock',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.lock_open,
                                    size: 20,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  Text(l10n.unlockNote),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete_locked',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.delete_forever,
                                    size: 20,
                                    color: AppColors.error,
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  Text(
                                    l10n.deletePermanently,
                                    style: textTheme.bodyLarge?.copyWith(
                                      color: AppColors.error,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ];
                        }
                        return [
                          PopupMenuItem(
                            value: 'lock',
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.lock_outline,
                                  size: 20,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Text(l10n.lockNote),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'export',
                            child: Row(
                              children: [
                                const Icon(Icons.ios_share_outlined, size: 20),
                                const SizedBox(width: AppSpacing.md),
                                Text(l10n.exportNote),
                              ],
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
                body: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl,
                          vertical: AppSpacing.md,
                        ),
                        child: Column(
                          key: _scrollContentKey,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _titleController,
                              focusNode: _titleFocusNode,
                              style: textTheme.headlineSmall,
                              decoration: InputDecoration(
                                hintText: l10n.noteTitleHint,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                              ),
                              onChanged: (val) {
                                _clearSearchHighlights();
                                notifier.updateContent(title: val);
                              },
                            ),
                            AppSpacing.vGapMd,
                            if (notifier.note.isChecklistMode) ...[
                              if (notifier.checklistTotalCount > 0) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value:
                                              notifier.checklistTotalCount == 0
                                              ? 0
                                              : notifier.checklistCompletedCount /
                                                    notifier
                                                        .checklistTotalCount,
                                          minHeight: 6,
                                          backgroundColor: theme
                                              .colorScheme
                                              .surfaceContainerHighest,
                                          valueColor:
                                              const AlwaysStoppedAnimation<
                                                Color
                                              >(AppColors.primary),
                                        ),
                                      ),
                                    ),
                                    AppSpacing.hGapMd,
                                    Text(
                                      l10n.checklistProgress(
                                        notifier.checklistCompletedCount,
                                        notifier.checklistTotalCount,
                                      ),
                                      style: textTheme.labelMedium?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                                AppSpacing.vGapSm,
                              ],
                              ChecklistEditorView(
                                items: notifier.checklistItems,
                                highlightQuery: _activeHighlightQuery,
                                controller: _checklistController,
                                onFocusOrSelectionChanged: () {
                                  final snap = _checklistController
                                      .captureActiveItemState(
                                        fallbackItemId:
                                            _lastActiveChecklistItemId,
                                      );
                                  if (snap != null) {
                                    _lastActiveField =
                                        NoteEditorFieldTarget.checklistItem;
                                    _lastActiveChecklistItemId = snap.itemId;
                                  }
                                  _scheduleSessionSync();
                                },
                                onItemChanged: (id, {text, isChecked}) {
                                  _clearSearchHighlights();
                                  notifier.updateChecklistItem(
                                    id,
                                    text: text,
                                    isChecked: isChecked,
                                  );
                                },
                                onItemAdded: (index) {
                                  _clearSearchHighlights();
                                  notifier.addChecklistItem(afterIndex: index);
                                },
                                onItemDeleted: (id) {
                                  _clearSearchHighlights();
                                  notifier.deleteChecklistItem(id);
                                },
                                onItemReordered: (oldIndex, newIndex) {
                                  _clearSearchHighlights();
                                  notifier.reorderChecklistItems(
                                    oldIndex,
                                    newIndex,
                                  );
                                },
                              ),
                            ] else
                              TextField(
                                key: _bodyFieldKey,
                                controller: _bodyController,
                                focusNode: _bodyFocusNode,
                                style: textTheme.bodyLarge,
                                maxLines: null,
                                keyboardType: TextInputType.multiline,
                                decoration: InputDecoration(
                                  hintText: l10n.noteBodyHint,
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                onChanged: (val) {
                                  _clearSearchHighlights();
                                  notifier.updateContent(body: val);
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Bottom Status Bar
                    Container(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: theme.colorScheme.outlineVariant,
                            width: 0.5,
                          ),
                        ),
                        color: theme.colorScheme.surface,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xl,
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (settings.showTimestamps)
                            Text(
                              l10n.editedAtDate(
                                _formatLastEdited(notifier.note.updatedAt),
                              ),
                              style: textTheme.bodySmall,
                            )
                          else
                            const SizedBox.shrink(),
                          Row(
                            children: [
                              // Autosave Indicator ("Saving..." / "Saved" / "Unsaved")
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: AppSpacing.sm,
                                ),
                                child: notifier.isSaving
                                    ? Text(
                                        l10n.savingStatus,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )
                                    : notifier.isDirty
                                    ? Text(
                                        l10n.unsavedStatus,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: AppColors.warning,
                                        ),
                                      )
                                    : Text(
                                        l10n.savedStatus,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                              ),
                              if (settings.showWordCount)
                                Text(
                                  l10n.wordsCount(notifier.wordCount),
                                  style: textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isVaultLocked)
            Positioned.fill(
              child: VaultUnlockScreen(
                onUnlocked: () {
                  // Vault is unlocked; provider notification rebuilds NoteEditorScreen
                  // and dismisses this overlay without losing scroll or cursor state.
                },
                onBack: () {
                  _clearActiveSessionState();
                  context.go('/');
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _handleLockNote(
    BuildContext context,
    NoteEditorNotifier notifier,
  ) async {
    final l10n = contextL10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.lockNoteConfirmTitle),
        content: Text(l10n.lockNoteConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
            ),
            child: Text(l10n.lockNote),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final vaultNotifier = ref.read(vaultProvider);
    await vaultNotifier.loadVaultState();
    if (!context.mounted) return;
    if (!vaultNotifier.hasVault) {
      final setupResult = await context.push<bool>('/setup');
      if (setupResult != true && !ref.read(vaultProvider).hasVault) {
        return;
      }
    }

    if (!ref.read(vaultProvider).isUnlocked) {
      if (!context.mounted) return;
      final unlocked = await context.push<bool>('/unlock');
      if (unlocked != true && !ref.read(vaultProvider).isUnlocked) {
        return;
      }
    }

    final key = ref.read(vaultProvider).vaultKey;
    if (key == null) return;

    await notifier.saveImmediately();
    await ref.read(notesRepositoryProvider).lockNote(widget.note.id, key);
    await ref.read(notesListProvider).loadNotes();

    if (context.mounted) {
      _clearActiveSessionState();
      AppSnackBar.show(context, message: l10n.noteLocked);
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleUnlockNote(BuildContext context) async {
    final l10n = contextL10n(context);
    final key = ref.read(vaultProvider).vaultKey;
    if (key == null) return;

    await ref.read(notesRepositoryProvider).unlockNote(widget.note.id, key);
    await ref.read(notesListProvider).loadNotes();

    if (context.mounted) {
      _clearActiveSessionState();
      AppSnackBar.show(context, message: l10n.noteUnlocked);
      Navigator.of(context).pop();
    }
  }

  void _handleDeleteLockedNote(BuildContext context) {
    final l10n = contextL10n(context);
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.deleteLockedNoteTitle),
        content: Text(l10n.deleteLockedNoteMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              await ref
                  .read(notesRepositoryProvider)
                  .deleteLockedNotePermanently(widget.note.id);
              if (context.mounted) {
                _clearActiveSessionState();
                AppSnackBar.show(context, message: l10n.lockedNoteDeleted);
                Navigator.of(context).pop();
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.white,
            ),
            child: Text(l10n.deletePermanently),
          ),
        ],
      ),
    );
  }
}
