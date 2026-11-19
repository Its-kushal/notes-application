import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaflock/core/crypto/vault_service.dart';
import 'package:leaflock/core/theme/app_theme.dart';
import 'package:leaflock/features/locked_notes/domain/locked_note_header.dart';
import 'package:leaflock/features/locked_notes/presentation/controllers/vault_providers.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/locked_notes_list_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/widgets/locked_note_card.dart';
import 'package:leaflock/features/locked_notes/services/locked_notes_search_service.dart';
import 'package:leaflock/features/notes/domain/note.dart';
import 'package:leaflock/features/notes/presentation/widgets/notes_empty_view.dart';
import 'package:leaflock/features/settings/data/settings_repository.dart';
import 'package:leaflock/features/settings/domain/app_settings.dart';
import 'package:leaflock/features/settings/presentation/controllers/settings_provider.dart';
import 'package:leaflock/l10n/app_localizations.dart';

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

class _TestVaultNotifier extends ChangeNotifier implements VaultNotifier {
  VaultState _testState;

  _TestVaultNotifier({bool hasVault = true, bool isUnlocked = true})
    : _testState = VaultState(
        hasVault: hasVault,
        isUnlocked: isUnlocked,
        hasRecoveryKey: true,
        credentialType: CredentialType.pin,
      );

  @override
  VaultState get state => _testState;

  @override
  bool get hasVault => _testState.hasVault;

  @override
  bool get isUnlocked => _testState.isUnlocked;

  @override
  CredentialType get credentialType => _testState.credentialType;

  @override
  Uint8List? get vaultKey => Uint8List(32);

  @override
  void lockVault() {
    _testState = _testState.copyWith(isUnlocked: false);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestLockedNotesNotifier extends ChangeNotifier
    implements LockedNotesNotifier {
  List<LockedNoteHeader> _headers;
  final Map<String, Note> _decryptedNotes;
  final LockedNotesSearchService _searchService = LockedNotesSearchService();
  int loadCallCount = 0;

  _TestLockedNotesNotifier({
    required List<LockedNoteHeader> headers,
    Map<String, Note>? decryptedNotes,
    _TestVaultNotifier? vaultNotifier,
  }) : _headers = List<LockedNoteHeader>.from(headers),
       _decryptedNotes = decryptedNotes ?? {} {
    _searchService.initializeFromNotes(_decryptedNotes.values.toList());
    vaultNotifier?.addListener(() {
      if (!vaultNotifier.isUnlocked) {
        _searchService.clear();
        _headers = const [];
        notifyListeners();
      }
    });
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
    loadCallCount++;
    _searchService.initializeFromNotes(_decryptedNotes.values.toList());
    notifyListeners();
  }

  @override
  Future<Note?> getDecryptedNote(String noteId) async {
    return _decryptedNotes[noteId];
  }

  @override
  Future<void> unlockNote(String noteId) async {
    _headers = _headers.where((h) => h.id != noteId).toList();
    _decryptedNotes.remove(noteId);
    await loadLockedNotes();
  }

  @override
  Future<void> deleteLockedNotePermanently(String noteId) async {
    _headers = _headers.where((h) => h.id != noteId).toList();
    _decryptedNotes.remove(noteId);
    await loadLockedNotes();
  }

  void updateNote(Note note) {
    _decryptedNotes[note.id] = note;
    _headers = _headers.map((h) {
      if (h.id == note.id) {
        return LockedNoteHeader(
          id: note.id,
          title: note.title,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(note.updatedAt),
        );
      }
      return h;
    }).toList();
    loadLockedNotes();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapWithApp({
  required Widget child,
  required _TestVaultNotifier vaultNotifier,
  required _TestLockedNotesNotifier lockedNotesNotifier,
  _FakeSettingsRepository? settingsRepo,
}) {
  final repo = settingsRepo ?? _FakeSettingsRepository();
  return ProviderScope(
    overrides: [
      vaultProvider.overrideWith((ref) => vaultNotifier),
      lockedNotesProvider.overrideWith((ref) => lockedNotesNotifier),
      settingsRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

void main() {
  setUpAll(() {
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

  group('K5: LockedNotesSearchService Core In-Memory Logic', () {
    late LockedNotesSearchService service;

    setUp(() {
      service = LockedNotesSearchService();
    });

    test(
      'Searches titles and bodies case-insensitively while vault is unlocked',
      () {
        final entries = [
          DecryptedNoteEntry(
            id: '1',
            title: 'Tax Documents 2025',
            body: 'Receipts for medical and travel expenses',
            updatedAt: DateTime(2026, 1, 1),
          ),
          DecryptedNoteEntry(
            id: '2',
            title: 'Shopping List',
            body: 'Almond milk, coffee beans, dark chocolate',
            updatedAt: DateTime(2026, 1, 2),
          ),
          DecryptedNoteEntry(
            id: '3',
            title: 'Investment Strategy',
            body: 'Quarterly review of index funds and bonds',
            updatedAt: DateTime(2026, 1, 3),
          ),
        ];

        service.initialize(entries);

        // Search title
        final taxResults = service.search('tax');
        expect(taxResults.length, 1);
        expect(taxResults.first.id, '1');
        expect(taxResults.first.title, 'Tax Documents 2025');

        // Search body case-insensitive
        final coffeeResults = service.search('COFFEE');
        expect(coffeeResults.length, 1);
        expect(coffeeResults.first.id, '2');

        // Search matching multiple
        final reviewResults = service.search('review');
        expect(reviewResults.length, 1);
        expect(reviewResults.first.id, '3');

        // Empty query returns all items
        final allResults = service.search('');
        expect(allResults.length, 3);
      },
    );

    test('Hand-written Latin diacritic folding works bidirectionally without external dependencies', () {
      final entries = [
        DecryptedNoteEntry(
          id: '1',
          title: 'Café Parisien',
          body: 'Best croissant and espresso in Montmartre',
          updatedAt: DateTime(2026, 1, 1),
        ),
        DecryptedNoteEntry(
          id: '2',
          title: 'My Professional Résumé',
          body: 'Updated curriculum vitae with recent Flutter projects',
          updatedAt: DateTime(2026, 1, 2),
        ),
        DecryptedNoteEntry(
          id: '3',
          title: 'El Niño Weather Pattern',
          body: 'Pacific ocean temperature anomalies report',
          updatedAt: DateTime(2026, 1, 3),
        ),
        DecryptedNoteEntry(
          id: '4',
          title: 'Façade Design',
          body: 'Modern architecture with limestone accents in Zürich',
          updatedAt: DateTime(2026, 1, 4),
        ),
      ];

      service.initialize(entries);

      // Plain query matches diacritic text
      expect(service.search('cafe').map((h) => h.id), contains('1'));
      expect(service.search('resume').map((h) => h.id), contains('2'));
      expect(service.search('nino').map((h) => h.id), contains('3'));
      expect(service.search('facade').map((h) => h.id), contains('4'));
      expect(service.search('zurich').map((h) => h.id), contains('4'));

      // Diacritic query matches plain/folded text
      expect(service.search('café').map((h) => h.id), contains('1'));
      expect(service.search('résumé').map((h) => h.id), contains('2'));
      expect(service.search('niño').map((h) => h.id), contains('3'));
      expect(service.search('Zürich').map((h) => h.id), contains('4'));
    });

    test('Non-matching query returns empty list', () {
      final entries = [
        DecryptedNoteEntry(
          id: '1',
          title: 'Secret Plans',
          body: 'Top secret vault data',
          updatedAt: DateTime.now(),
        ),
      ];
      service.initialize(entries);

      final results = service.search('nonexistent keyword xyz');
      expect(results, isEmpty);
    });

    test('clear() completely purges cached index and results from memory', () {
      final entries = [
        DecryptedNoteEntry(
          id: '1',
          title: 'Confidential Notes',
          body: 'Confidential information',
          updatedAt: DateTime.now(),
        ),
      ];
      service.initialize(entries);
      expect(service.search('confidential').length, 1);

      service.clear();

      expect(service.isIndexed, isFalse);
      expect(service.indexedCount, 0);
      expect(service.search('confidential'), isEmpty);
    });

    test('Host benchmark: 1,000 locked notes search completes in under 50 ms', () {
      final largeEntries = List.generate(1000, (i) {
        return DecryptedNoteEntry(
          id: 'note_$i',
          title: 'Confidential Document #$i: Café & Résumé review',
          body:
              'Body text with encrypted secret details $i regarding Niño weather and Zürich investments.',
          updatedAt: DateTime(2026, 1, 1).add(Duration(minutes: i)),
        );
      });

      service.initialize(largeEntries);
      expect(service.indexedCount, 1000);

      final stopwatch = Stopwatch()..start();
      final results = service.search('cafe');
      stopwatch.stop();

      expect(results.length, 1000);
      expect(
        stopwatch.elapsedMilliseconds,
        lessThan(50),
        reason: 'Search over 1,000 notes must complete in under 50 ms on host',
      );
    });
  });

  group('K5: LockedNotesListScreen Search Integration & Security Flags', () {
    testWidgets('App-bar search icon toggles search bar open and closed', (
      tester,
    ) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Note One',
          updatedAt: DateTime(2026, 1, 1),
        ),
      ];
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(headers: headers);

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Search bar not initially visible
      expect(find.byType(TextField), findsNothing);

      // Search icon in app bar is present
      final searchIconBtn = find.widgetWithIcon(IconButton, Icons.search);
      expect(searchIconBtn, findsOneWidget);

      // Tap search icon -> search bar opens
      await tester.tap(searchIconBtn);
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);

      // Tap search icon again -> search bar closes
      await tester.tap(searchIconBtn);
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('Search input field has strict privacy properties', (
      tester,
    ) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Note 1',
          updatedAt: DateTime(2026, 1, 1),
        ),
      ];
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(headers: headers);

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Open search bar
      await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
      await tester.pumpAndSettle();

      final textFieldFinder = find.byType(TextField);
      expect(textFieldFinder, findsOneWidget);

      final textField = tester.widget<TextField>(textFieldFinder);
      expect(
        textField.keyboardType,
        TextInputType.text,
        reason: 'keyboardType must be TextInputType.text, not visiblePassword',
      );
      expect(
        textField.enableSuggestions,
        isFalse,
        reason: 'enableSuggestions must be false',
      );
      expect(
        textField.autocorrect,
        isFalse,
        reason: 'autocorrect must be false',
      );
      expect(
        textField.enableIMEPersonalizedLearning,
        isFalse,
        reason: 'enableIMEPersonalizedLearning must be false to prevent keyboard learning',
      );
    });

    testWidgets('Search query has 200 ms debounce', (tester) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Meeting with Alice',
          updatedAt: DateTime(2026, 1, 1),
        ),
        LockedNoteHeader(
          id: '2',
          title: 'Grocery Run',
          updatedAt: DateTime(2026, 1, 2),
        ),
      ];
      final decrypted = {
        '1': Note.create(
          id: '1',
          title: 'Meeting with Alice',
          body: 'Project roadmap',
        ).copyWith(isLocked: true),
        '2': Note.create(
          id: '2',
          title: 'Grocery Run',
          body: 'Buy fruit',
        ).copyWith(isLocked: true),
      };
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(
        headers: headers,
        decryptedNotes: decrypted,
        vaultNotifier: vaultNotifier,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Open search
      await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
      await tester.pumpAndSettle();

      // Both cards are visible initially
      expect(find.text('Meeting with Alice'), findsOneWidget);
      expect(find.text('Grocery Run'), findsOneWidget);

      // Enter search query
      await tester.enterText(find.byType(TextField), 'Alice');
      // Pump 100 ms (before debounce threshold 200 ms)
      await tester.pump(const Duration(milliseconds: 100));
      // Still both cards visible because debounce has not fired
      expect(find.text('Meeting with Alice'), findsOneWidget);
      expect(find.text('Grocery Run'), findsOneWidget);

      // Advance another 150 ms (total 250 ms, past 200 ms debounce)
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();

      // Now only matching card is visible
      expect(find.text('Meeting with Alice'), findsOneWidget);
      expect(find.text('Grocery Run'), findsNothing);
    });

    testWidgets('Clear button clears search query and restores full list', (
      tester,
    ) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Alpha Note',
          updatedAt: DateTime(2026, 1, 1),
        ),
        LockedNoteHeader(
          id: '2',
          title: 'Beta Note',
          updatedAt: DateTime(2026, 1, 2),
        ),
      ];
      final decrypted = {
        '1': Note.create(
          id: '1',
          title: 'Alpha Note',
          body: 'First',
        ).copyWith(isLocked: true),
        '2': Note.create(
          id: '2',
          title: 'Beta Note',
          body: 'Second',
        ).copyWith(isLocked: true),
      };
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(
        headers: headers,
        decryptedNotes: decrypted,
        vaultNotifier: vaultNotifier,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Open search
      await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
      await tester.pumpAndSettle();

      // Search for Alpha
      await tester.enterText(find.byType(TextField), 'Alpha');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.text('Alpha Note'), findsOneWidget);
      expect(find.text('Beta Note'), findsNothing);

      // Find clear button
      final clearBtn = find.byTooltip('Clear search');
      expect(clearBtn, findsOneWidget);

      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      // Search field is cleared and both notes are visible
      expect(find.text('Alpha Note'), findsOneWidget);
      expect(find.text('Beta Note'), findsOneWidget);
    });

    testWidgets('Search displays empty view when no notes match query', (
      tester,
    ) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Personal Diary',
          updatedAt: DateTime(2026, 1, 1),
        ),
      ];
      final decrypted = {
        '1': Note.create(
          id: '1',
          title: 'Personal Diary',
          body: 'Private thoughts',
        ).copyWith(isLocked: true),
      };
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(
        headers: headers,
        decryptedNotes: decrypted,
        vaultNotifier: vaultNotifier,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Unicorns');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.byType(NotesEmptyView), findsOneWidget);
      expect(find.text('No notes found'), findsOneWidget);
      expect(
        find.text('Try searching for different keywords.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Results are displayed as blurred title-only cards with zero body leakage',
      (tester) async {
        final headers = [
          LockedNoteHeader(
            id: '1',
            title: 'Financial Records',
            updatedAt: DateTime(2026, 1, 1),
          ),
        ];
        final decrypted = {
          '1': Note.create(
            id: '1',
            title: 'Financial Records',
            body: 'SECRET_BANK_ACCOUNT_9999',
          ).copyWith(isLocked: true),
        };
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(
          headers: headers,
          decryptedNotes: decrypted,
          vaultNotifier: vaultNotifier,
        );

        await tester.pumpWidget(
          _wrapWithApp(
            child: const LockedNotesListScreen(),
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
        await tester.pumpAndSettle();

        // Search by body content
        await tester.enterText(find.byType(TextField), 'SECRET_BANK');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        // Card is displayed
        expect(find.byType(LockedNoteCard), findsOneWidget);
        expect(find.text('Financial Records'), findsOneWidget);

        // Verify ZERO body leakage in widget tree
        expect(find.text('SECRET_BANK_ACCOUNT_9999'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(LockedNoteCard),
            matching: find.textContaining('SECRET_BANK'),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('Search index and results are purged on screen exit', (
      tester,
    ) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Note 1',
          updatedAt: DateTime(2026, 1, 1),
        ),
      ];
      final decrypted = {
        '1': Note.create(
          id: '1',
          title: 'Note 1',
          body: 'Secret',
        ).copyWith(isLocked: true),
      };
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(
        headers: headers,
        decryptedNotes: decrypted,
        vaultNotifier: vaultNotifier,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Open search and enter query
      await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Secret');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(lockedNotifier.searchService.isIndexed, isTrue);

      // Replace screen with empty container (simulate navigating away / dispose)
      await tester.pumpWidget(
        _wrapWithApp(
          child: const Scaffold(body: Text('Home')),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Search service index must be purged
      expect(lockedNotifier.searchService.isIndexed, isFalse);
    });

    testWidgets('Search index is purged on vault lock', (tester) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Note 1',
          updatedAt: DateTime(2026, 1, 1),
        ),
      ];
      final decrypted = {
        '1': Note.create(
          id: '1',
          title: 'Note 1',
          body: 'Secret content',
        ).copyWith(isLocked: true),
      };
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(
        headers: headers,
        decryptedNotes: decrypted,
        vaultNotifier: vaultNotifier,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(lockedNotifier.searchService.isIndexed, isTrue);

      // Lock vault
      vaultNotifier.lockVault();
      await tester.pump();

      expect(lockedNotifier.searchService.isIndexed, isFalse);
    });

    testWidgets('App backgrounding purges search index and results', (
      tester,
    ) async {
      final headers = [
        LockedNoteHeader(
          id: '1',
          title: 'Note 1',
          updatedAt: DateTime(2026, 1, 1),
        ),
      ];
      final decrypted = {
        '1': Note.create(
          id: '1',
          title: 'Note 1',
          body: 'Secret body',
        ).copyWith(isLocked: true),
      };
      final vaultNotifier = _TestVaultNotifier();
      final lockedNotifier = _TestLockedNotesNotifier(
        headers: headers,
        decryptedNotes: decrypted,
        vaultNotifier: vaultNotifier,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          child: const LockedNotesListScreen(),
          vaultNotifier: vaultNotifier,
          lockedNotesNotifier: lockedNotifier,
        ),
      );
      await tester.pumpAndSettle();

      // Open search
      await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Secret');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(lockedNotifier.searchService.isIndexed, isTrue);

      // Simulate AppLifecycleState.paused via inactive -> hidden -> paused
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(lockedNotifier.searchService.isIndexed, isFalse);

      // Restore lifecycle
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets(
      'Dynamic search refresh: editing or deleting a locked note updates search index immediately',
      (tester) async {
        final headers = [
          LockedNoteHeader(
            id: '1',
            title: 'Old Project',
            updatedAt: DateTime(2026, 1, 1),
          ),
        ];
        final decrypted = {
          '1': Note.create(
            id: '1',
            title: 'Old Project',
            body: 'Old content',
          ).copyWith(isLocked: true),
        };
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(
          headers: headers,
          decryptedNotes: decrypted,
          vaultNotifier: vaultNotifier,
        );

        await tester.pumpWidget(
          _wrapWithApp(
            child: const LockedNotesListScreen(),
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
          ),
        );
        await tester.pumpAndSettle();

        // Open search
        await tester.tap(find.widgetWithIcon(IconButton, Icons.search));
        await tester.pumpAndSettle();

        // Search for "New Project" -> empty
        await tester.enterText(find.byType(TextField), 'New Project');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('No notes found'), findsOneWidget);

        // Now dynamically update the note (simulate editing note in editor)
        lockedNotifier.updateNote(
          Note.create(
            id: '1',
            title: 'New Project Title',
            body: 'Brand new project details',
          ).copyWith(
            isLocked: true,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        await tester.pumpAndSettle();

        // Search matches the updated note immediately
        expect(find.text('New Project Title'), findsOneWidget);

        // Now delete the note
        await lockedNotifier.deleteLockedNotePermanently('1');
        await tester.pumpAndSettle();

        // Search results update immediately to empty
        expect(find.text('No notes found'), findsOneWidget);
        expect(find.text('New Project Title'), findsNothing);
      },
    );
  });
}
