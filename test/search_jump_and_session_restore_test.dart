import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:leaflock/core/constants/app_colors.dart';
import 'package:leaflock/core/crypto/vault_service.dart';
import 'package:leaflock/core/database/app_database.dart';
import 'package:leaflock/core/services/editor_session_service.dart';
import 'package:leaflock/core/theme/app_theme.dart';
import 'package:leaflock/core/utils/search_match_utils.dart';
import 'package:leaflock/features/locked_notes/domain/locked_note_header.dart';
import 'package:leaflock/features/locked_notes/presentation/controllers/vault_providers.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/locked_notes_list_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/vault_unlock_screen.dart';
import 'package:leaflock/features/locked_notes/services/locked_notes_search_service.dart';
import 'package:leaflock/features/notes/data/notes_repository.dart';
import 'package:leaflock/features/notes/domain/checklist_item.dart';
import 'package:leaflock/features/notes/domain/folder.dart';
import 'package:leaflock/features/notes/domain/note.dart';
import 'package:leaflock/features/notes/domain/note_restore_state.dart';
import 'package:leaflock/features/notes/domain/note_sort.dart';
import 'package:leaflock/features/notes/presentation/controllers/notes_providers.dart';
import 'package:leaflock/features/notes/presentation/screens/note_editor_screen.dart';
import 'package:leaflock/features/settings/data/settings_repository.dart';
import 'package:leaflock/features/settings/domain/app_settings.dart';
import 'package:leaflock/features/settings/presentation/controllers/settings_provider.dart';
import 'package:leaflock/l10n/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeSettingsRepository implements SettingsRepository {
  AppSettings _settings = const AppSettings();

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  @override
  Future<void> updateSetting(String key, String value) async {
    final map = _settings.toMap();
    map[key] = value;
    _settings = AppSettings.fromMap(map);
  }
}

class _FakeNotesRepository implements NotesRepository {
  final Map<String, Note> _notes = {};

  void seed(Note note) {
    _notes[note.id] = note;
  }

  @override
  Future<Note?> getNoteById(String id) async => _notes[id];

  @override
  Future<Note> insertNote(Note note) async {
    _notes[note.id] = note;
    return note;
  }

  @override
  Future<void> updateNoteContent({
    required String id,
    required String title,
    required String body,
    String? checklistJson,
    bool? isChecklistMode,
    required int wordCount,
    int? updatedAt,
  }) async {
    final existing = _notes[id];
    if (existing == null) return;
    _notes[id] = existing.copyWith(
      title: title,
      body: body,
      checklistJson: checklistJson,
      isChecklistMode: isChecklistMode ?? existing.isChecklistMode,
      wordCount: wordCount,
      updatedAt: updatedAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<List<Note>> getActiveNotes({
    bool includeArchived = false,
    String? folderId,
    NoteSortOption? sortOption,
  }) async {
    return _notes.values
        .where((n) => !n.isLocked && n.trashedAt == null)
        .toList();
  }

  @override
  Future<List<Folder>> getFolders() async => const [];

  @override
  Future<int> purgeExpiredTrash({int retentionDays = 30}) async => 0;

  @override
  Future<void> updateLockedNoteContent({
    required String id,
    required String title,
    required String body,
    String? checklistJson,
    bool? isChecklistMode,
    required Uint8List vaultKey,
    int? updatedAt,
  }) async {
    final existing = _notes[id];
    if (existing == null) return;
    _notes[id] = existing.copyWith(
      title: title,
      body: body,
      checklistJson: checklistJson,
      isChecklistMode: isChecklistMode ?? existing.isChecklistMode,
      updatedAt: updatedAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<Note?> getLockedNoteById(String id, Uint8List vaultKey) async =>
      _notes[id];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestVaultNotifier extends ChangeNotifier implements VaultNotifier {
  VaultState _state;
  Uint8List? _key;

  _TestVaultNotifier({
    bool hasVault = true,
    bool isUnlocked = true,
    Uint8List? vaultKey,
  }) : _state = VaultState(
         hasVault: hasVault,
         isUnlocked: isUnlocked,
         hasRecoveryKey: true,
         credentialType: CredentialType.pin,
       ),
       _key = isUnlocked ? (vaultKey ?? Uint8List(32)) : null;

  @override
  VaultState get state => _state;

  @override
  bool get hasVault => _state.hasVault;

  @override
  bool get isUnlocked => _state.isUnlocked;

  @override
  CredentialType get credentialType => _state.credentialType;

  @override
  Uint8List? get vaultKey => _key;

  @override
  void lockVault() {
    _key = null;
    _state = _state.copyWith(isUnlocked: false);
    notifyListeners();
  }

  @override
  Future<void> unlockVault(String secret) async {
    _key = Uint8List(32);
    _state = _state.copyWith(isUnlocked: true);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestLockedNotesNotifier extends ChangeNotifier
    implements LockedNotesNotifier {
  final List<LockedNoteHeader> _headers;
  final Map<String, Note> _decryptedNotes;
  final LockedNotesSearchService _searchService = LockedNotesSearchService();

  _TestLockedNotesNotifier({
    required List<LockedNoteHeader> headers,
    required Map<String, Note> decryptedNotes,
    required _TestVaultNotifier vaultNotifier,
  }) : _headers = List<LockedNoteHeader>.from(headers),
       _decryptedNotes = Map<String, Note>.from(decryptedNotes) {
    _searchService.initializeFromNotes(_decryptedNotes.values.toList());
  }

  @override
  List<LockedNoteHeader> get headers => _headers;

  @override
  List<Note> get notes => _headers
      .map(
        (h) => Note.create(id: h.id, title: h.title, body: '').copyWith(
          isLocked: true,
          updatedAt: h.updatedAt.millisecondsSinceEpoch,
        ),
      )
      .toList();

  @override
  bool get isLoading => false;

  @override
  String? get errorMessage => null;

  @override
  LockedNotesSearchService get searchService => _searchService;

  @override
  List<LockedNoteHeader> search(String query) => _searchService.search(query);

  @override
  void clearSearch() => _searchService.clear();

  @override
  Future<void> loadLockedNotes() async {
    notifyListeners();
  }

  @override
  Future<Note?> getDecryptedNote(String noteId) async =>
      _decryptedNotes[noteId];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.leaflock.app/security'),
          (call) async => null,
        );
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.leaflock.app/security'),
          null,
        );
  });

  group('Search match utilities & highlight controller', () {
    test('findSearchMatchRanges handles case, diacritics, and expansions', () {
      const text = 'Visit Café on Straße and another cafe nearby.';
      final cafeRanges = findSearchMatchRanges(text, 'cafe');
      expect(cafeRanges.length, 2);
      expect(
        text.substring(cafeRanges[0].start, cafeRanges[0].end),
        equals('Café'),
      );
      expect(
        text.substring(cafeRanges[1].start, cafeRanges[1].end),
        equals('cafe'),
      );

      final strasseRanges = findSearchMatchRanges(text, 'strasse');
      expect(strasseRanges.length, 1);
      expect(
        text.substring(strasseRanges[0].start, strasseRanges[0].end),
        equals('Straße'),
      );
    });

    testWidgets('SearchHighlightController highlights and clears spans', (
      tester,
    ) async {
      final controller = SearchHighlightController(
        text: 'Alpha beta alpha',
        highlightQuery: 'alpha',
      );

      late TextSpan builtSpan;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) {
              builtSpan = controller.buildTextSpan(
                context: context,
                style: Theme.of(context).textTheme.bodyLarge,
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final highlightedSpans = (builtSpan.children ?? [])
          .whereType<TextSpan>()
          .where(
            (s) => s.style?.backgroundColor == AppColors.searchHighlightLight,
          )
          .toList();
      expect(highlightedSpans.length, 2);
      expect(highlightedSpans[0].text, 'Alpha');
      expect(highlightedSpans[1].text, 'alpha');

      controller.clearHighlight();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) {
              builtSpan = controller.buildTextSpan(
                context: context,
                style: Theme.of(context).textTheme.bodyLarge,
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(builtSpan.children, isNull);
      controller.dispose();
    });
  });

  group('NoteEditorScreen search jump-to-match', () {
    testWidgets(
      'scrolls to first body match, sets cursor without opening keyboard, and clears highlight on edit',
      (tester) async {
        final lines = List.generate(
          60,
          (i) => i == 45
              ? 'Line 45 has targetKeyword here.'
              : 'Line $i filler paragraph text for scrolling.',
        );
        final note = Note.create(
          title: 'Project targetKeyword Overview',
          body: lines.join('\n'),
        );
        final repo = _FakeNotesRepository()..seed(note);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesRepositoryProvider.overrideWithValue(repo),
              settingsRepositoryProvider.overrideWithValue(
                _FakeSettingsRepository(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NoteEditorScreen(
                note: note,
                initialSearchQuery: 'targetKeyword',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollView = tester.widget<SingleChildScrollView>(
          find.byType(SingleChildScrollView),
        );
        // Must have scrolled well past the top (line 45 is deep in the note)
        expect(scrollView.controller!.offset, greaterThan(200.0));

        // Body TextField has cursor positioned at the match, without gaining focus
        final bodyField = tester.widget<TextField>(
          find.byType(TextField).last,
        );
        final bodyCtrl = bodyField.controller as SearchHighlightController;
        final expectedOffset = note.body.indexOf('targetKeyword');
        expect(bodyCtrl.selection.isCollapsed, isTrue);
        expect(bodyCtrl.selection.baseOffset, expectedOffset);
        expect(bodyCtrl.highlightQuery, 'targetKeyword');
        expect(bodyField.focusNode!.hasFocus, isFalse);

        // Editing clears highlight across title & body
        await tester.enterText(
          find.byType(TextField).last,
          '${note.body} edited',
        );
        await tester.pump();
        expect(bodyCtrl.highlightQuery, isNull);
      },
    );

    testWidgets('checklist mode scrolls to matching item and highlights it', (
      tester,
    ) async {
      final items = List.generate(
        35,
        (i) => ChecklistItem(
          id: 'item-$i',
          text: i == 28 ? 'Buy specialMatchMilk today' : 'Routine task $i',
        ),
      );
      final note = Note.create(
        title: 'Groceries',
        body: items.map((e) => e.text).join('\n'),
        checklistJson: ChecklistItem.encodeList(items),
        isChecklistMode: true,
      );
      final repo = _FakeNotesRepository()..seed(note);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(repo),
            settingsRepositoryProvider.overrideWithValue(
              _FakeSettingsRepository(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NoteEditorScreen(
              note: note,
              initialSearchQuery: 'specialMatchMilk',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      expect(scrollView.controller!.offset, greaterThan(150.0));
      expect(find.text('Buy specialMatchMilk today'), findsOneWidget);

      // No EditableText / TextField auto-focused
      for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
        expect(field.focusNode?.hasFocus ?? false, isFalse);
      }
    });
  });

  group('App switching, locked-note preservation, and process-kill state', () {
    testWidgets(
      'locking vault while viewing a locked note opened from LockedNotesListScreen keeps NoteEditorScreen on top and preserves scroll + conditional focus',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final longBody = List.generate(
          60,
          (i) => 'Confidential line $i with plenty of text',
        ).join('\n');
        final lockedNote = Note.create(
          id: 'locked-1',
          title: 'Vault Note',
          body: longBody,
        ).copyWith(isLocked: true);
        final repo = _FakeNotesRepository()..seed(lockedNote);
        final lockedNotifier = _TestLockedNotesNotifier(
          headers: [
            LockedNoteHeader(
              id: lockedNote.id,
              title: lockedNote.title,
              updatedAt: DateTime(2026, 1, 1),
            ),
          ],
          decryptedNotes: {lockedNote.id: lockedNote},
          vaultNotifier: vaultNotifier,
        );

        final router = GoRouter(
          initialLocation: '/locked',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('HomeScreen')),
            ),
            GoRoute(
              path: '/locked',
              builder: (_, _) => const LockedNotesListScreen(),
            ),
            GoRoute(
              path: '/unlock',
              builder: (_, _) => const VaultUnlockScreen(),
            ),
            GoRoute(
              path: '/note/:id',
              builder: (_, state) {
                final extra = state.extra;
                if (extra is NoteEditorLaunchArgs) {
                  return NoteEditorScreen(
                    note: extra.note,
                    initialSearchQuery: extra.searchQuery,
                    initialRestoreState: extra.restoreState,
                  );
                }
                return NoteEditorScreen(note: extra as Note);
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              vaultProvider.overrideWith((ref) => vaultNotifier),
              lockedNotesProvider.overrideWith((ref) => lockedNotifier),
              notesRepositoryProvider.overrideWithValue(repo),
              settingsRepositoryProvider.overrideWithValue(
                _FakeSettingsRepository(),
              ),
            ],
            child: MaterialApp.router(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap locked note card to open editor on top of /locked
        await tester.tap(find.text('Vault Note'));
        await tester.pumpAndSettle();
        expect(find.byType(NoteEditorScreen), findsOneWidget);

        // Scroll down and focus body field to simulate active editing
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        final scrollOffsetBefore = tester
            .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
            .controller!
            .offset;
        expect(scrollOffsetBefore, greaterThan(100.0));

        // Tap visible portion of body TextField to focus it
        await tester.tapAt(const Offset(200, 300));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byType(TextField).last).focusNode!.hasFocus,
          isTrue,
        );

        // Simulate app switching -> vault locks
        vaultNotifier.lockVault();
        await tester.pumpAndSettle();

        // NoteEditorScreen MUST remain on top with inline VaultUnlockScreen overlay
        // (LockedNotesListScreen underneath must NOT hijack router to /unlock)
        expect(find.byType(NoteEditorScreen), findsOneWidget);
        expect(find.byType(VaultUnlockScreen), findsOneWidget);

        // Unlock vault
        await vaultNotifier.unlockVault('123456');
        await tester.pumpAndSettle();

        // Barrier gone, same note, same scroll offset, and editing focus restored
        expect(find.byType(VaultUnlockScreen), findsNothing);
        expect(find.byType(NoteEditorScreen), findsOneWidget);
        expect(
          tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .controller!
              .offset,
          equals(scrollOffsetBefore),
        );
        expect(
          tester.widget<TextField>(find.byType(TextField).last).focusNode!.hasFocus,
          isTrue,
        );
      },
    );

    testWidgets(
      'NoteEditorScreen initialRestoreState restores scroll + cursor and only focuses when wasEditing is true',
      (tester) async {
        final longBody = List.generate(
          60,
          (i) => 'Line $i sample content for restoration check.',
        ).join('\n');
        final note = Note.create(title: 'Restore Me', body: longBody);
        final repo = _FakeNotesRepository()..seed(note);

        // 1. Viewing only (wasEditing: false)
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesRepositoryProvider.overrideWithValue(repo),
              settingsRepositoryProvider.overrideWithValue(
                _FakeSettingsRepository(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NoteEditorScreen(
                note: note,
                initialRestoreState: NoteRestoreState(
                  noteId: note.id,
                  isLocked: false,
                  scrollOffset: 220.0,
                  focusedTarget: NoteEditorFieldTarget.body,
                  selectionBase: 120,
                  selectionExtent: 120,
                  wasEditing: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .controller!
              .offset,
          closeTo(220.0, 1.0),
        );
        final bodyField1 = tester.widget<TextField>(find.byType(TextField).last);
        expect(bodyField1.controller!.selection.baseOffset, 120);
        expect(bodyField1.focusNode!.hasFocus, isFalse);

        // 2. Active editing (wasEditing: true) with cursor inside the scrolled viewport
        final line15Offset = longBody.indexOf('Line 15');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesRepositoryProvider.overrideWithValue(repo),
              settingsRepositoryProvider.overrideWithValue(
                _FakeSettingsRepository(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NoteEditorScreen(
                key: const ValueKey('editing-restore'),
                note: note,
                initialRestoreState: NoteRestoreState(
                  noteId: note.id,
                  isLocked: false,
                  scrollOffset: 180.0,
                  focusedTarget: NoteEditorFieldTarget.body,
                  selectionBase: line15Offset,
                  selectionExtent: line15Offset,
                  wasEditing: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .controller!
              .offset,
          closeTo(180.0, 1.0),
        );
        final bodyField2 = tester.widget<TextField>(find.byType(TextField).last);
        expect(bodyField2.controller!.selection.baseOffset, line15Offset);
        expect(bodyField2.focusNode!.hasFocus, isTrue);
      },
    );

    test('NoteRestoreState serializes only non-sensitive metadata', () {
      const state = NoteRestoreState(
        noteId: 'note-123',
        isLocked: true,
        scrollOffset: 245.5,
        focusedTarget: NoteEditorFieldTarget.checklistItem,
        checklistItemId: 'item-7',
        selectionBase: 4,
        selectionExtent: 4,
        wasEditing: true,
      );

      final map = state.toMap();
      expect(map.containsKey('title'), isFalse);
      expect(map.containsKey('body'), isFalse);
      expect(map.containsKey('searchQuery'), isFalse);

      final decoded = NoteRestoreState.fromMap(map);
      expect(decoded.noteId, 'note-123');
      expect(decoded.isLocked, isTrue);
      expect(decoded.scrollOffset, 245.5);
      expect(decoded.focusedTarget, NoteEditorFieldTarget.checklistItem);
      expect(decoded.checklistItemId, 'item-7');
      expect(decoded.selectionBase, 4);
      expect(decoded.selectionExtent, 4);
      expect(decoded.wasEditing, isTrue);
    });

    test('flushActiveEditor persists locked-note edits before vaultKey is wiped', () async {
      final appDb = AppDatabase(
        customFactory: databaseFactoryFfi,
        customPath: inMemoryDatabasePath,
      );
      await appDb.initialize(overridePassword: 'test_db_password');
      final repo = SqlNotesRepository(appDatabase: appDb);

      final vaultKey = Uint8List.fromList(List.generate(32, (i) => i + 1));
      final note = Note.create(title: 'Secret', body: 'Initial secret');
      await repo.insertNote(note);
      await repo.lockNote(note.id, vaultKey);
      final lockedNote = (await repo.getLockedNoteById(note.id, vaultKey))!;

      Uint8List? activeKey = vaultKey;
      final editorNotifier = NoteEditorNotifier(
        repo,
        lockedNote,
        getVaultKey: () => activeKey,
      );
      final sessionService = EditorSessionService();
      sessionService.registerActiveEditorFlush(() {
        editorNotifier.saveImmediately();
      });

      editorNotifier.updateContent(body: 'Edited right before app switch');
      expect(editorNotifier.isDirty, isTrue);

      // Flush runs synchronously before lock clears key
      sessionService.flushActiveEditor();
      activeKey = null; // Simulate vaultNotifier.lockVault() immediately clearing key

      await Future<void>.delayed(const Duration(milliseconds: 50));

      final reloaded = await repo.getLockedNoteById(note.id, vaultKey);
      expect(reloaded!.body, 'Edited right before app switch');

      editorNotifier.dispose();
      await appDb.close();
    });
  });
}
