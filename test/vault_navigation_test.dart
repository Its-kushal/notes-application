import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:leaflock/core/crypto/recovery_key_service.dart';
import 'package:leaflock/core/crypto/vault_service.dart';
import 'package:leaflock/features/locked_notes/presentation/controllers/vault_providers.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/locked_notes_list_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/vault_recovery_key_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/vault_recovery_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/vault_setup_screen.dart';
import 'package:leaflock/features/locked_notes/presentation/screens/vault_unlock_screen.dart';
import 'package:leaflock/features/notes/domain/note.dart';
import 'package:leaflock/features/notes/presentation/screens/note_editor_screen.dart';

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

  Widget buildRouterApp({
    required GoRouter router,
    required _TestVaultNotifier vaultNotifier,
    _FakeVaultService? vaultService,
  }) {
    return ProviderScope(
      overrides: [
        vaultProvider.overrideWith((ref) => vaultNotifier),
        if (vaultService != null)
          vaultServiceProvider.overrideWithValue(vaultService),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  group('VaultUnlockScreen Back Navigation', () {
    testWidgets(
      'shows explicit back arrow and tapping it with empty stack navigates to /',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: false,
        );
        final router = GoRouter(
          initialLocation: '/unlock',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/unlock',
              builder: (_, _) => const VaultUnlockScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(find.text('Unlock notes'), findsOneWidget);
        // Explicit back arrow must be present
        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
        expect(vaultNotifier.isUnlocked, isFalse);
      },
    );

    testWidgets('tapping back arrow with history pops to previous screen', (
      tester,
    ) async {
      final vaultNotifier = _TestVaultNotifier(
        hasVault: true,
        isUnlocked: false,
      );
      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('HomeScreenContent')),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => context.push('/unlock'),
                child: const Text('GoUnlock'),
              ),
            ),
          ),
          GoRoute(
            path: '/unlock',
            builder: (_, _) => const VaultUnlockScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        buildRouterApp(router: router, vaultNotifier: vaultNotifier),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('GoUnlock'));
      await tester.pumpAndSettle();

      expect(find.text('Unlock notes'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('GoUnlock'), findsOneWidget);
      expect(vaultNotifier.isUnlocked, isFalse);
    });

    testWidgets(
      'system back with empty stack navigates to / and keeps vault locked',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: false,
        );
        final router = GoRouter(
          initialLocation: '/unlock',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/unlock',
              builder: (_, _) => const VaultUnlockScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(find.text('Unlock notes'), findsOneWidget);

        // Simulate system Back button
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
        expect(vaultNotifier.isUnlocked, isFalse);
      },
    );
  });

  group('LockedNotesListScreen Back Navigation', () {
    testWidgets(
      'shows explicit back arrow and tapping it with empty stack navigates to /',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final router = GoRouter(
          initialLocation: '/locked',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/locked',
              builder: (_, _) => const LockedNotesListScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locked Notes'), findsOneWidget);
        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping back arrow does NOT lock vault (vault remains unlocked)',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final router = GoRouter(
          initialLocation: '/locked',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/locked',
              builder: (_, _) => const LockedNotesListScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(vaultNotifier.isUnlocked, isTrue);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
        // Vault must REMAIN unlocked when backing out
        expect(vaultNotifier.isUnlocked, isTrue);
        expect(vaultNotifier.lockCount, equals(0));
      },
    );

    testWidgets(
      'tapping back arrow with history pops to previous screen without locking',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final router = GoRouter(
          initialLocation: '/settings',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/settings',
              builder: (context, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => context.push('/locked'),
                  child: const Text('GoLocked'),
                ),
              ),
            ),
            GoRoute(
              path: '/locked',
              builder: (_, _) => const LockedNotesListScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('GoLocked'));
        await tester.pumpAndSettle();

        expect(find.text('Locked Notes'), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(find.text('GoLocked'), findsOneWidget);
        expect(vaultNotifier.isUnlocked, isTrue);
        expect(vaultNotifier.lockCount, equals(0));
      },
    );

    testWidgets(
      'system back navigates to / and preserves unlocked vault state',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final router = GoRouter(
          initialLocation: '/locked',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/locked',
              builder: (_, _) => const LockedNotesListScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
        expect(vaultNotifier.isUnlocked, isTrue);
        expect(vaultNotifier.lockCount, equals(0));
      },
    );
  });

  group('VaultSetupScreen Multi-Step Back Navigation', () {
    testWidgets(
      'shows back arrow with empty stack at base step and navigates to /',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: false,
          isUnlocked: false,
        );
        final router = GoRouter(
          initialLocation: '/setup',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/setup',
              builder: (_, _) => const VaultSetupScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(find.text('Set up locked notes'), findsOneWidget);
        expect(find.text('Enter your new PIN'), findsOneWidget);

        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
      },
    );

    testWidgets(
      'advancing to step 2 then tapping back arrow steps back to step 1',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final vaultNotifier = _TestVaultNotifier(
          hasVault: false,
          isUnlocked: false,
        );
        final router = GoRouter(
          initialLocation: '/setup',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/setup',
              builder: (_, _) => const VaultSetupScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        // Enter 6-digit PIN in step 1
        for (final digit in ['1', '2', '3', '4', '5', '6']) {
          await tester.tap(find.widgetWithText(InkWell, digit));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Confirm your PIN'), findsOneWidget);

        // Tap back arrow: should return to Step 1, NOT exit to home
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(find.text('Enter your new PIN'), findsOneWidget);
        expect(find.text('HomeScreenContent'), findsNothing);
      },
    );

    testWidgets(
      'advancing to step 2 then pressing system back steps back to step 1',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final vaultNotifier = _TestVaultNotifier(
          hasVault: false,
          isUnlocked: false,
        );
        final router = GoRouter(
          initialLocation: '/setup',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/setup',
              builder: (_, _) => const VaultSetupScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        for (final digit in ['1', '2', '3', '4', '5', '6']) {
          await tester.tap(find.widgetWithText(InkWell, digit));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Confirm your PIN'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('Enter your new PIN'), findsOneWidget);
        expect(find.text('HomeScreenContent'), findsNothing);
      },
    );
  });

  group('VaultRecoveryScreen Multi-Step Back Navigation', () {
    testWidgets(
      'shows back arrow at step 0 with empty stack and navigates to /',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: false,
        );
        final fakeVaultService = _FakeVaultService(metadata: null);
        final router = GoRouter(
          initialLocation: '/vault/recover',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/vault/recover',
              builder: (_, _) => const VaultRecoveryScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(
            router: router,
            vaultNotifier: vaultNotifier,
            vaultService: fakeVaultService,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Enter your recovery key'), findsOneWidget);
        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
      },
    );

    testWidgets(
      'system back at step 1 returns to step 0 instead of aborting flow',
      (tester) async {
        final validKey = RecoveryKeyService.generateKey();
        final recoveryBytes = RecoveryKeyService.decodeKey(validKey);
        final recoverySalt = Uint8List(16);
        final recoveryIv = Uint8List(12);
        final wrapBox = await RecoveryKeyService.wrapVaultKey(
          vaultKey: Uint8List(32),
          recoveryKeyBytes: recoveryBytes,
          salt: recoverySalt,
          iv: recoveryIv,
        );
        final fakeMeta = VaultMetadata(
          salt: Uint8List(16),
          kdfAlgorithm: 'argon2id',
          kdfIterations: 1000,
          credentialType: CredentialType.pin,
          wrappedVaultKey: Uint8List(32),
          wrappedVaultKeyIv: Uint8List(12),
          wrappedVaultKeyTag: Uint8List(16),
          version: 3,
          recoverySalt: recoverySalt,
          recoveryWrappedKey: Uint8List.fromList(wrapBox.cipherText),
          recoveryIv: recoveryIv,
          recoveryTag: Uint8List.fromList(wrapBox.mac.bytes),
          recoveryVersion: 1,
          createdAt: 0,
          updatedAt: 0,
        );
        final fakeVaultService = _FakeVaultService(metadata: fakeMeta);
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: false,
        );

        final router = GoRouter(
          initialLocation: '/vault/recover',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/vault/recover',
              builder: (_, _) => const VaultRecoveryScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(
            router: router,
            vaultNotifier: vaultNotifier,
            vaultService: fakeVaultService,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Enter your recovery key'), findsOneWidget);

        await tester.enterText(find.byType(TextField), validKey);
        await tester.tap(find.text('Verify Recovery Key'));
        await tester.pumpAndSettle();

        expect(find.text('Enter your new PIN'), findsOneWidget);

        // System back on step 1 must return to step 0
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('Enter your recovery key'), findsOneWidget);
        expect(find.text('HomeScreenContent'), findsNothing);
      },
    );
  });

  group('VaultRecoveryKeyScreen Multi-Step Back Navigation', () {
    testWidgets(
      'shows back arrow at step 0 with empty stack and navigates to /',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: false,
        );
        final fakeVaultService = _FakeVaultService(metadata: null);
        final router = GoRouter(
          initialLocation: '/vault/recovery-key',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/vault/recovery-key',
              builder: (_, _) =>
                  const VaultRecoveryKeyScreen(isRegenerating: true),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(
            router: router,
            vaultNotifier: vaultNotifier,
            vaultService: fakeVaultService,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Enter your current PIN'), findsOneWidget);
        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
      },
    );

    testWidgets(
      'system back at step 1 returns to step 0 instead of aborting screen',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: false,
        );
        final fakeVaultService = _FakeVaultService(metadata: null);
        final router = GoRouter(
          initialLocation: '/vault/recovery-key',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/vault/recovery-key',
              builder: (_, _) =>
                  const VaultRecoveryKeyScreen(isRegenerating: true),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(
            router: router,
            vaultNotifier: vaultNotifier,
            vaultService: fakeVaultService,
          ),
        );
        await tester.pumpAndSettle();

        for (final digit in ['1', '2', '3', '4', '5', '6']) {
          await tester.tap(find.widgetWithText(InkWell, digit));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('Write down your recovery key'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('Enter your current PIN'), findsOneWidget);
        expect(find.text('HomeScreenContent'), findsNothing);
      },
    );
  });

  group('Resume from Background Navigation', () {
    testWidgets(
      'resume after background redirects to VaultUnlockScreen which shows back arrow returning home',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final router = GoRouter(
          initialLocation: '/locked',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/locked',
              builder: (_, _) => const LockedNotesListScreen(),
            ),
            GoRoute(
              path: '/unlock',
              builder: (_, _) => const VaultUnlockScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locked Notes'), findsOneWidget);

        // Simulate app backgrounding: vault locks
        vaultNotifier.lockVault();
        await tester.pumpAndSettle();

        // Screen redirects to /unlock
        expect(find.text('Unlock notes'), findsOneWidget);

        // Back arrow must be visible and tapping it navigates to /
        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
      },
    );
  });

  group('Locked Note Editor Background & In-Place Unlock Barrier', () {
    testWidgets(
      'backgrounding while in locked note covers editor with VaultUnlockScreen barrier and back navigates to /',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final lockedNote = Note.create(
          title: 'Secret Plans',
          body: 'Top secret content here.',
        ).copyWith(isLocked: true);

        final router = GoRouter(
          initialLocation: '/note/${lockedNote.id}',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/note/:id',
              builder: (_, _) => NoteEditorScreen(note: lockedNote),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        // Note content is visible initially
        expect(find.text('Secret Plans'), findsOneWidget);
        expect(find.text('Top secret content here.'), findsOneWidget);
        expect(find.text('Unlock notes'), findsNothing);

        // Vault locks on backgrounding
        vaultNotifier.lockVault();
        await tester.pumpAndSettle();

        // Unlock barrier is now visible on top of the note editor
        expect(find.text('Unlock notes'), findsOneWidget);

        // Pressing back on unlock barrier exits safely to /
        final backButton = find.descendant(
          of: find.byType(VaultUnlockScreen),
          matching: find.byTooltip('Back'),
        );
        expect(backButton, findsOneWidget);
        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('HomeScreenContent'), findsOneWidget);
      },
    );

    testWidgets(
      'unlocking dismisses barrier and preserves note editor state and scroll offset',
      (tester) async {
        final vaultNotifier = _TestVaultNotifier(
          hasVault: true,
          isUnlocked: true,
        );
        final longBody = List.generate(
          50,
          (i) => 'Line $i of long confidential text',
        ).join('\n');
        final lockedNote = Note.create(
          title: 'Long Secret Note',
          body: longBody,
        ).copyWith(isLocked: true);

        final router = GoRouter(
          initialLocation: '/note/${lockedNote.id}',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: Text('HomeScreenContent')),
            ),
            GoRoute(
              path: '/note/:id',
              builder: (_, _) => NoteEditorScreen(note: lockedNote),
            ),
          ],
        );

        await tester.pumpWidget(
          buildRouterApp(router: router, vaultNotifier: vaultNotifier),
        );
        await tester.pumpAndSettle();

        expect(find.text('Long Secret Note'), findsOneWidget);

        // Scroll down
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();

        final scrollableBefore = tester.widget<SingleChildScrollView>(
          find.byType(SingleChildScrollView),
        );
        final offsetBefore = scrollableBefore.controller!.offset;
        expect(offsetBefore, greaterThan(100.0));

        // Background app -> locks vault
        vaultNotifier.lockVault();
        await tester.pumpAndSettle();

        expect(find.text('Unlock notes'), findsOneWidget);

        // Unlock vault
        await vaultNotifier.unlockVault('1234');
        await tester.pumpAndSettle();

        // Barrier dismissed
        expect(find.text('Unlock notes'), findsNothing);
        expect(find.text('Long Secret Note'), findsOneWidget);

        // Scroll position is preserved
        final scrollableAfter = tester.widget<SingleChildScrollView>(
          find.byType(SingleChildScrollView),
        );
        expect(scrollableAfter.controller!.offset, equals(offsetBefore));
      },
    );
  });
}

class _TestVaultNotifier extends ChangeNotifier implements VaultNotifier {
  VaultState _testState;
  int lockCount = 0;

  _TestVaultNotifier({bool hasVault = true, bool isUnlocked = false})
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
  Uint8List? get vaultKey => null;

  @override
  void lockVault() {
    lockCount++;
    _testState = _testState.copyWith(isUnlocked: false);
    notifyListeners();
  }

  @override
  Future<void> unlockVault(String secret) async {
    _testState = _testState.copyWith(isUnlocked: true);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeVaultService implements VaultService {
  final VaultMetadata? metadata;
  _FakeVaultService({required this.metadata});

  @override
  Future<VaultMetadata?> getVaultMetadata() async => metadata;

  @override
  Future<int> getRemainingRecoveryLockoutSeconds() async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
