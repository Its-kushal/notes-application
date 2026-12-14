import 'note.dart';

/// Identifies which field inside [NoteEditorScreen] held focus or cursor state.
enum NoteEditorFieldTarget {
  title,
  body,
  checklistItem;

  static NoteEditorFieldTarget? fromWire(String? value) {
    return switch (value) {
      'title' => NoteEditorFieldTarget.title,
      'body' => NoteEditorFieldTarget.body,
      'checklistItem' => NoteEditorFieldTarget.checklistItem,
      _ => null,
    };
  }
}

/// Non-sensitive state needed to restore an open note's scroll position,
/// cursor/selection, and active editing focus across app locks or OS kills.
///
/// Never stores note title, body, checklist text, or search queries.
class NoteRestoreState {
  final String noteId;
  final bool isLocked;
  final double scrollOffset;
  final NoteEditorFieldTarget? focusedTarget;
  final String? checklistItemId;
  final int selectionBase;
  final int selectionExtent;
  final bool wasEditing;

  const NoteRestoreState({
    required this.noteId,
    required this.isLocked,
    this.scrollOffset = 0.0,
    this.focusedTarget,
    this.checklistItemId,
    this.selectionBase = -1,
    this.selectionExtent = -1,
    this.wasEditing = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'noteId': noteId,
      'isLocked': isLocked,
      'scrollOffset': scrollOffset,
      'focusedTarget': focusedTarget?.name,
      'checklistItemId': checklistItemId,
      'selectionBase': selectionBase,
      'selectionExtent': selectionExtent,
      'wasEditing': wasEditing,
    };
  }

  factory NoteRestoreState.fromMap(Map<dynamic, dynamic> map) {
    final noteId = map['noteId'] as String? ?? '';
    final isLocked = map['isLocked'] as bool? ?? false;
    final rawOffset = map['scrollOffset'];
    final scrollOffset = rawOffset is num ? rawOffset.toDouble() : 0.0;
    final focusedTarget = NoteEditorFieldTarget.fromWire(
      map['focusedTarget'] as String?,
    );
    final checklistItemId = map['checklistItemId'] as String?;
    final selectionBase = (map['selectionBase'] as num?)?.toInt() ?? -1;
    final selectionExtent = (map['selectionExtent'] as num?)?.toInt() ?? -1;
    final wasEditing = map['wasEditing'] as bool? ?? false;

    return NoteRestoreState(
      noteId: noteId,
      isLocked: isLocked,
      scrollOffset: scrollOffset,
      focusedTarget: focusedTarget,
      checklistItemId: checklistItemId,
      selectionBase: selectionBase,
      selectionExtent: selectionExtent,
      wasEditing: wasEditing,
    );
  }
}

/// Route `extra` payload for opening `/note/:id`.
class NoteEditorLaunchArgs {
  final Note note;
  final String? searchQuery;
  final NoteRestoreState? restoreState;

  const NoteEditorLaunchArgs({
    required this.note,
    this.searchQuery,
    this.restoreState,
  });
}
