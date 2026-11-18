import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaflock/core/crypto/vault_service.dart';
import 'package:leaflock/core/theme/app_theme.dart';
import 'package:leaflock/features/locked_notes/domain/locked_note_header.dart';
import 'package:leaflock/features/locked_notes/presentation/controllers/vault_providers.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/locked_notes_list_screen.dart';
import 'package:leaflock/features/notes/domain/note.dart';
import 'package:leaflock/features/settings/data/settings_repository.dart';
import 'package:leaflock/features/settings/domain/app_settings.dart';
import 'package:leaflock/features/settings/presentation/controllers/settings_provider.dart';
import 'package:leaflock/l10n/app_localizations.dart';

class _FakeSettingsRepository implements SettingsRepository {
  AppSettings _settings;
  _FakeSettingsRepository([this._settings = const AppSettings()]);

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
  final List<Note> _notes;
  _TestLockedNotesNotifier(this._notes);

  @override
  List<Note> get notes => _notes;

  @override
  List<LockedNoteHeader> get headers => _notes
      .map(
        (n) => LockedNoteHeader(
          id: n.id,
          title: n.title,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(n.updatedAt),
        ),
      )
      .toList();

  @override
  bool get isLoading => false;

  @override
  String? get errorMessage => null;

  @override
  Future<void> loadLockedNotes() async {}

  @override
  Future<void> unlockNote(String noteId) async {}

  @override
  Future<void> deleteLockedNotePermanently(String noteId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<Note> _sampleNotes() {
  return [
    Note.create(
      title: 'Secret Passport Details',
      body: 'Passport number 12345678 expiring 2030',
    ).copyWith(isLocked: true),
    Note.create(
      title: 'Bank Vault Code',
      body: 'Combination 44-88-22',
    ).copyWith(isLocked: true),
    Note.create(
      title: 'Cryptographic Seed Phrase',
      body: 'apple banana cherry dog elephant fox grape',
    ).copyWith(isLocked: true),
    Note.create(
      title: 'Tax Documents 2025',
      body: 'Quarterly estimated taxes filed on schedule',
    ).copyWith(isLocked: true),
  ];
}

Widget _createTestApp({
  required _FakeSettingsRepository settingsRepo,
  required _TestVaultNotifier vaultNotifier,
  required _TestLockedNotesNotifier lockedNotesNotifier,
  TextScaler? textScaler,
}) {
  return ProviderScope(
    overrides: [
      settingsRepositoryProvider.overrideWithValue(settingsRepo),
      vaultProvider.overrideWith((ref) => vaultNotifier),
      lockedNotesProvider.overrideWith((ref) => lockedNotesNotifier),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(
          textScaler: textScaler ?? const TextScaler.linear(1.0),
        ),
        child: const LockedNotesListScreen(),
      ),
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

  group('K3: AppSettings Domain & Notifier Tests', () {
    test('Default AppSettings has lockedNotesLayout == "list"', () {
      const settings = AppSettings();
      expect(settings.lockedNotesLayout, 'list');
    });

    test('AppSettings copyWith updates lockedNotesLayout', () {
      const settings = AppSettings();
      final updated = settings.copyWith(lockedNotesLayout: 'grid');
      expect(updated.lockedNotesLayout, 'grid');
    });

    test('AppSettings toMap and fromMap serialize and deserialize lockedNotesLayout', () {
      const settings = AppSettings(lockedNotesLayout: 'grid');
      final map = settings.toMap();
      expect(map[AppSettings.keyLockedNotesLayout], 'grid');

      final restored = AppSettings.fromMap(map);
      expect(restored.lockedNotesLayout, 'grid');
    });

    test(
      'AppSettings.fromMap defaults lockedNotesLayout to "list" when omitted',
      () {
        final restored = AppSettings.fromMap({});
        expect(restored.lockedNotesLayout, 'list');
      },
    );

    test(
      'AppSettingsNotifier toggles layout and persists via repository',
      () async {
        final fakeRepo = _FakeSettingsRepository();
        final notifier = AppSettingsNotifier(fakeRepo);
        await notifier.loadSettings();

        expect(notifier.settings.lockedNotesLayout, 'list');

        await notifier.toggleLockedNotesLayout();
        expect(notifier.settings.lockedNotesLayout, 'grid');

        final saved = await fakeRepo.loadSettings();
        expect(saved.lockedNotesLayout, 'grid');

        await notifier.toggleLockedNotesLayout();
        expect(notifier.settings.lockedNotesLayout, 'list');
        final saved2 = await fakeRepo.loadSettings();
        expect(saved2.lockedNotesLayout, 'list');
      },
    );
  });

  group('K3: LockedNotesListScreen Layout Toggle Widget Tests', () {
    testWidgets(
      'Toggle button exists, defaults to list mode, shows grid icon and TalkBack tooltip',
      (tester) async {
        final fakeRepo = _FakeSettingsRepository();
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(_sampleNotes());

        await tester.pumpWidget(
          _createTestApp(
            settingsRepo: fakeRepo,
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
          ),
        );
        await tester.pumpAndSettle();

        // Verify toggle button exists in AppBar actions
        final toggleFinder = find.byTooltip('Switch to grid');
        expect(toggleFinder, findsOneWidget);

        // Icon should be grid_view_outlined indicating tap will switch to grid
        expect(
          find.widgetWithIcon(IconButton, Icons.grid_view_outlined),
          findsOneWidget,
        );

        // Default layout must be ListView
        expect(find.byType(ListView), findsOneWidget);
        expect(find.byType(GridView), findsNothing);
      },
    );

    testWidgets(
      'Tapping toggle switches to 2-column grid and updates TalkBack label & icon',
      (tester) async {
        final fakeRepo = _FakeSettingsRepository();
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(_sampleNotes());

        await tester.pumpWidget(
          _createTestApp(
            settingsRepo: fakeRepo,
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
          ),
        );
        await tester.pumpAndSettle();

        // Tap toggle button
        final toggleFinder = find.byTooltip('Switch to grid');
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();

        // Tooltip / TalkBack label should now announce "Switch to list"
        expect(find.byTooltip('Switch to list'), findsOneWidget);
        expect(
          find.widgetWithIcon(IconButton, Icons.view_agenda_outlined),
          findsOneWidget,
        );

        // GridView must be present with crossAxisCount == 2
        final gridFinder = find.byType(GridView);
        expect(gridFinder, findsOneWidget);
        expect(find.byType(ListView), findsNothing);

        final gridView = tester.widget<GridView>(gridFinder);
        final delegate =
            gridView.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, 2);

        // Setting must be persisted in repository
        final persisted = await fakeRepo.loadSettings();
        expect(persisted.lockedNotesLayout, 'grid');

        // Tap again to switch back to list
        await tester.tap(find.byTooltip('Switch to list'));
        await tester.pumpAndSettle();

        expect(find.byTooltip('Switch to grid'), findsOneWidget);
        expect(find.byType(ListView), findsOneWidget);
        expect(find.byType(GridView), findsNothing);

        final persisted2 = await fakeRepo.loadSettings();
        expect(persisted2.lockedNotesLayout, 'list');
      },
    );

    testWidgets(
      'Initializes in grid mode when user preference was previously persisted',
      (tester) async {
        final fakeRepo = _FakeSettingsRepository(
          const AppSettings(lockedNotesLayout: 'grid'),
        );
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(_sampleNotes());

        await tester.pumpWidget(
          _createTestApp(
            settingsRepo: fakeRepo,
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
          ),
        );
        await tester.pumpAndSettle();

        // Directly renders grid
        expect(find.byType(GridView), findsOneWidget);
        expect(find.byTooltip('Switch to list'), findsOneWidget);
        expect(
          find.widgetWithIcon(IconButton, Icons.view_agenda_outlined),
          findsOneWidget,
        );
      },
    );
  });

  group('K3: Responsive Layout & Accessibility Tests', () {
    testWidgets(
      'Renders cleanly at font scale 1.5 in portrait without clipping or RenderFlex overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeRepo = _FakeSettingsRepository();
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(_sampleNotes());

        await tester.pumpWidget(
          _createTestApp(
            settingsRepo: fakeRepo,
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
            textScaler: const TextScaler.linear(1.5),
          ),
        );
        await tester.pumpAndSettle();

        // Verify list mode with font scale 1.5 has no RenderFlex overflow
        expect(tester.takeException(), isNull);
        expect(find.text('Secret Passport Details'), findsOneWidget);

        // Switch to grid mode at font scale 1.5
        await tester.tap(find.byTooltip('Switch to grid'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(GridView), findsOneWidget);
        expect(find.text('Secret Passport Details'), findsOneWidget);
      },
    );

    testWidgets(
      'Renders cleanly in landscape orientation at font scale 1.5 without clipping or overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeRepo = _FakeSettingsRepository(
          const AppSettings(lockedNotesLayout: 'grid'),
        );
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(_sampleNotes());

        await tester.pumpWidget(
          _createTestApp(
            settingsRepo: fakeRepo,
            vaultNotifier: vaultNotifier,
            lockedNotesNotifier: lockedNotifier,
            textScaler: const TextScaler.linear(1.5),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final gridFinder = find.byType(GridView);
        expect(gridFinder, findsOneWidget);

        final gridView = tester.widget<GridView>(gridFinder);
        final delegate =
            gridView.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, 2);

        // Switch to list mode in landscape
        await tester.tap(find.byTooltip('Switch to list'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(ListView), findsOneWidget);
      },
    );
  });
}
