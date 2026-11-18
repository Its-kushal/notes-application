import 'package:flutter/foundation.dart';

/// Lightweight metadata header for a locked note.
///
/// Holds strictly [id], [title], and [updatedAt] for sorting and presentation.
/// By architectural guarantee, this model contains NO note body, NO checklist
/// content, NO pinned status, and NO folder reference to prevent any plaintext
/// leakage into the UI or accessibility hierarchies.
@immutable
class LockedNoteHeader {
  final String id;
  final String title;
  final DateTime updatedAt;

  const LockedNoteHeader({
    required this.id,
    required this.title,
    required this.updatedAt,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LockedNoteHeader &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(id, title, updatedAt);

  @override
  String toString() =>
      'LockedNoteHeader(id: $id, title: $title, updatedAt: $updatedAt)';
}
