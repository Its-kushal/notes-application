import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:leaflock/core/crypto/vault_service.dart';
import 'package:leaflock/core/theme/app_theme.dart';
import 'package:leaflock/features/locked_notes/domain/locked_note_header.dart';
import 'package:leaflock/features/locked_notes/presentation/controllers/vault_providers.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/locked_notes_list_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/widgets/locked_note_card.dart';
import 'package:leaflock/features/notes/domain/note.dart';
import 'package:leaflock/features/notes/presentation/screens/note_editor_screen.dart';
import 'package:leaflock/features/settings/data/settings_repository.dart';
import 'package:leaflock/features/settings/domain/app_settings.dart';
import 'package:leaflock/features/settings/presentation/controllers/settings_provider.dart';
import 'package:leaflock/l10n/app_localizations.dart';

class _FakeSettingsRepository implements SettingsRepository {
  AppSettings _settings = const AppSettings();
  _FakeSettingsRepository();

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
  final List<LockedNoteHeader> _headers;
  final Map<String, Note> _decryptedNotes;
  int decryptCallCount = 0;

  _TestLockedNotesNotifier({
    required this._headers,
    Map<String, Note>? decryptedNotes,
  }) : _decryptedNotes = decryptedNotes ?? {};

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
  Future<void> loadLockedNotes() async {}

  @override
  Future<Note?> getDecryptedNote(String noteId) async {
    decryptCallCount++;
    return _decryptedNotes[noteId];
  }

  @override
  Future<void> unlockNote(String noteId) async {}

  @override
  Future<void> deleteLockedNotePermanently(String noteId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapWithLocalizations(Widget child) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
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

  group('K4: LockedNoteHeader Domain Model Specification', () {
    test('LockedNoteHeader stores id, title, and updatedAt', () {
      final now = DateTime(2026, 11, 17, 10, 0, 0);
      final header = LockedNoteHeader(
        id: 'header-123',
        title: 'Top Secret Document',
        updatedAt: now,
      );

      expect(header.id, 'header-123');
      expect(header.title, 'Top Secret Document');
      expect(header.updatedAt, now);
    });

    test(
      'LockedNoteHeader does not expose body, isPinned, or folderId fields',
      () {
        final header = LockedNoteHeader(
          id: 'header-456',
          title: 'Confidential Notes',
          updatedAt: DateTime.now(),
        );

        // Verify strict data model: only id, title, updatedAt exist
        final dynamic dynHeader = header;
        expect(() => dynHeader.id, returnsNormally);
        expect(() => dynHeader.title, returnsNormally);
        expect(() => dynHeader.updatedAt, returnsNormally);

        // Attempting to access body, isPinned, folderId must throw NoSuchMethodError
        expect(() => dynHeader.body, throwsNoSuchMethodError);
        expect(() => dynHeader.isPinned, throwsNoSuchMethodError);
        expect(() => dynHeader.folderId, throwsNoSuchMethodError);
      },
    );
  });

  group('K4: LockedNoteCard UI & Placeholder Rendering', () {
    testWidgets(
      'List mode renders title, lock icon, and blurred placeholder bars',
      (tester) async {
        final header = LockedNoteHeader(
          id: 'note-1',
          title: 'Swiss Bank Account',
          updatedAt: DateTime(2026, 11, 17),
        );

        await tester.pumpWidget(
          _wrapWithLocalizations(
            LockedNoteCard(header: header, isGrid: false, onTap: () {}),
          ),
        );
        await tester.pumpAndSettle();

        // Title must be displayed
        expect(find.text('Swiss Bank Account'), findsOneWidget);
        // Lock icon must be displayed
        expect(find.byIcon(Icons.lock), findsOneWidget);
        // Blurred generic placeholder bars must exist
        expect(find.byType(LockedNoteCardPlaceholder), findsOneWidget);
      },
    );

    testWidgets(
      'Grid mode renders title, lock icon, and blurred placeholder bars',
      (tester) async {
        final header = LockedNoteHeader(
          id: 'note-2',
          title: 'Crypto Wallet Recovery Seed',
          updatedAt: DateTime(2026, 11, 17),
        );

        await tester.pumpWidget(
          _wrapWithLocalizations(
            LockedNoteCard(header: header, isGrid: true, onTap: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Crypto Wallet Recovery Seed'), findsOneWidget);
        expect(find.byIcon(Icons.lock), findsOneWidget);
        expect(find.byType(LockedNoteCardPlaceholder), findsOneWidget);
      },
    );

    testWidgets('Empty title displays localized "Untitled note"', (
      tester,
    ) async {
      final header = LockedNoteHeader(
        id: 'note-empty',
        title: '',
        updatedAt: DateTime(2026, 11, 17),
      );

      await tester.pumpWidget(
        _wrapWithLocalizations(
          LockedNoteCard(header: header, isGrid: false, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Untitled note'), findsOneWidget);
    });
  });

  group('K4: Zero Body Leakage & Privacy Verification', () {
    testWidgets(
      'Note body NEVER leaks into widget tree, render objects, or semantics',
      (tester) async {
        const secretBody = 'CLASSIFIED_OMEGA_SECRET_BODY_NEVER_LEAK_12345';
        final header = LockedNoteHeader(
          id: 'classified-1',
          title: 'Mission Blueprint',
          updatedAt: DateTime(2026, 11, 17),
        );

        await tester.pumpWidget(
          _wrapWithLocalizations(
            Column(
              children: [
                LockedNoteCard(header: header, isGrid: false, onTap: () {}),
                LockedNoteCard(header: header, isGrid: true, onTap: () {}),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Check widget tree: no widget contains secretBody
        expect(find.textContaining(secretBody), findsNothing);
        expect(find.text(secretBody), findsNothing);

        // 2. Check all Text and RichText widgets
        for (final widget in tester.allWidgets) {
          if (widget is Text) {
            expect(widget.data?.contains(secretBody) ?? false, isFalse);
            expect(
              widget.textSpan?.toPlainText().contains(secretBody) ?? false,
              isFalse,
            );
          } else if (widget is RichText) {
            expect(widget.text.toPlainText().contains(secretBody), isFalse);
          }
        }

        // 3. Check RenderParagraph objects
        for (final element in find.byType(LockedNoteCard).evaluate()) {
          element.visitChildren((child) {
            void checkRenderObject(RenderObject? renderObject) {
              if (renderObject is RenderParagraph) {
                expect(
                  renderObject.text.toPlainText().contains(secretBody),
                  isFalse,
                );
              }
            }

            checkRenderObject(child.renderObject);
          });
        }

        // 4. Check Semantics tree
        final handle = tester.ensureSemantics();
        final semanticsData = tester.getSemantics(
          find.byType(LockedNoteCard).first,
        );
        expect(semanticsData.label.contains(secretBody), isFalse);
        expect(semanticsData.tooltip.contains(secretBody), isFalse);
        expect(semanticsData.value.contains(secretBody), isFalse);
        expect(semanticsData.hint.contains(secretBody), isFalse);
        handle.dispose();
      },
    );
  });

  group('K4: TalkBack Accessibility Semantics', () {
    testWidgets(
      'TalkBack label announces "<title>, locked note, content hidden"',
      (tester) async {
        final handle = tester.ensureSemantics();
        final header = LockedNoteHeader(
          id: 'note-talkback',
          title: 'Project Phoenix',
          updatedAt: DateTime(2026, 11, 17),
        );

        await tester.pumpWidget(
          _wrapWithLocalizations(
            LockedNoteCard(header: header, isGrid: false, onTap: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final semanticsFinder = find.bySemanticsLabel(
          'Project Phoenix, locked note, content hidden',
        );
        expect(semanticsFinder, findsOneWidget);

        handle.dispose();
      },
    );

    testWidgets(
      'Empty title TalkBack announces "Untitled note, locked note, content hidden"',
      (tester) async {
        final handle = tester.ensureSemantics();
        final header = LockedNoteHeader(
          id: 'note-empty-talkback',
          title: '',
          updatedAt: DateTime(2026, 11, 17),
        );

        await tester.pumpWidget(
          _wrapWithLocalizations(
            LockedNoteCard(header: header, isGrid: false, onTap: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final semanticsFinder = find.bySemanticsLabel(
          'Untitled note, locked note, content hidden',
        );
        expect(semanticsFinder, findsOneWidget);

        handle.dispose();
      },
    );
  });

  group('K4: On-Demand Decryption & NoteEditorScreen Navigation', () {
    testWidgets(
      'Tapping locked note card decrypts on demand and navigates to NoteEditorScreen',
      (tester) async {
        final header = LockedNoteHeader(
          id: 'locked-note-99',
          title: 'Financial Portfolios',
          updatedAt: DateTime(2026, 11, 17),
        );
        final decryptedNote = Note.create(
          id: 'locked-note-99',
          title: 'Financial Portfolios',
          body: 'Confidential stocks and bonds allocations.',
        ).copyWith(isLocked: true);

        final fakeSettings = _FakeSettingsRepository();
        final vaultNotifier = _TestVaultNotifier();
        final lockedNotifier = _TestLockedNotesNotifier(
          headers: [header],
          decryptedNotes: {'locked-note-99': decryptedNote},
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
              routes: [
                GoRoute(
                  path: 'note/:id',
                  builder: (context, state) {
                    final note =
                        state.extra as Note? ??
                        Note.create(id: state.pathParameters['id']);
                    return NoteEditorScreen(note: note);
                  },
                ),
              ],
            ),
            GoRoute(
              path: '/note/:id',
              builder: (context, state) {
                final note =
                    state.extra as Note? ??
                    Note.create(id: state.pathParameters['id']);
                return NoteEditorScreen(note: note);
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(fakeSettings),
              vaultProvider.overrideWith((ref) => vaultNotifier),
              lockedNotesProvider.overrideWith((ref) => lockedNotifier),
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

        expect(find.text('Financial Portfolios'), findsOneWidget);
        // Secret body must NOT be visible before tapping
        expect(
          find.text('Confidential stocks and bonds allocations.'),
          findsNothing,
        );

        // Tap on the card
        await tester.tap(find.text('Financial Portfolios'));
        await tester.pumpAndSettle();

        // Navigated to NoteEditorScreen and now shows the decrypted note body
        expect(find.byType(NoteEditorScreen), findsOneWidget);
        expect(
          find.text('Confidential stocks and bonds allocations.'),
          findsOneWidget,
        );
      },
    );
  });
}
