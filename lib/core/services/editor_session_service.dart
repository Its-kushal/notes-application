import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/notes/domain/note_restore_state.dart';

/// Coordinates active editor persistence across app lifecycle transitions
/// and OS background process kills (via Android `savedInstanceState`).
class EditorSessionService {
  final MethodChannel channel;
  VoidCallback? _flushActiveEditor;
  NoteRestoreState? _pendingRestoreState;

  EditorSessionService({
    this.channel = const MethodChannel('com.leaflock.app/security'),
  });

  /// Registers a callback from the active [NoteEditorScreen] so [LeafLockApp]
  /// can flush pending autosaves before locking the vault on backgrounding.
  void registerActiveEditorFlush(VoidCallback callback) {
    _flushActiveEditor = callback;
  }

  /// Unregisters [callback] only if it is the currently active callback.
  void unregisterActiveEditorFlush(VoidCallback callback) {
    if (_flushActiveEditor == callback) {
      _flushActiveEditor = null;
    }
  }

  /// Synchronously triggers the active editor's save/snapshot logic before
  /// the vault key is cleared.
  void flushActiveEditor() {
    _flushActiveEditor?.call();
  }

  /// Pushes the active note's non-sensitive restoration metadata to the
  /// Android host so it survives OS background process death via `savedInstanceState`.
  /// Pass `null` when exiting the editor.
  Future<void> setActiveNoteRestoreState(NoteRestoreState? state) async {
    try {
      await channel.invokeMethod('setActiveNoteRestoreState', state?.toMap());
    } catch (_) {}
  }

  /// Reads and clears any pending [NoteRestoreState] restored from Android
  /// `savedInstanceState` after an OS background process kill.
  Future<NoteRestoreState?> consumePendingNoteRestoreState() async {
    if (_pendingRestoreState != null) {
      final cached = _pendingRestoreState;
      _pendingRestoreState = null;
      return cached;
    }
    try {
      final result = await channel.invokeMethod<dynamic>(
        'consumePendingNoteRestoreState',
      );
      if (result is Map) {
        final parsed = NoteRestoreState.fromMap(result);
        if (parsed.noteId.isNotEmpty) {
          return parsed;
        }
      }
    } catch (_) {}
    return null;
  }

  @visibleForTesting
  void setPendingRestoreForTesting(NoteRestoreState? state) {
    _pendingRestoreState = state;
  }
}

final editorSessionServiceProvider = Provider<EditorSessionService>((ref) {
  return EditorSessionService();
});
