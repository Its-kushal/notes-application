# LeafLock M8 Kanban Board

## Workflow Columns
| Backlog | Doing (limit 1) | Review | Done | Blocked |
| :--- | :--- | :--- | :--- | :--- |
| | | | K1, K2, K3, K4, K5, K6, K7, K8 | |

---

## Active Cards

*(No active card currently in Doing)*

---

## Completed Cards

### [Done] K8: Release Engineering & Physical Device Verification
- **Status**: Done
- **Owner**: Worker 8
- **Acceptance Criteria**:
  - [x] Bump version in `pubspec.yaml` to `0.9.1+3`.
  - [x] Documentation updated: `INSTALL.md`, `PRIVACY.md`, `FRIENDS_TEST_GUIDE.md`.
  - [x] Signed universal release APK `LeafLock-0.9.1-3.apk` and `.sha256` built and verified via `apksigner` and `aapt`.
  - [x] Obsolete `LeafLock-0.9.0-2.apk` removed from `share/` and flutter-apk build outputs.
  - [x] Physical device verification pass (D-1 to D-8) executed with throwaway "ZZ test" notes on connected device.
  - [x] Honest verification reporting with UNVERIFIED status for unconfirmed checks.

### [Done] K7: Codebase Hygiene & Cleanup
- **Status**: Done
- **Owner**: Worker 7
- **Acceptance Criteria**:
  - [x] `dart fix --dry-run` reviewed, then applied; `dart format` applied across codebase.
  - [x] 57 unreferenced ARB keys deleted and localizations regenerated (`flutter gen-l10n`).
  - [x] Duplicate dialog and app-bar code across vault screens deduplicated.
  - [x] `test/d1_synchronous_benchmark_test.dart` deleted and benchmark metrics recorded in `README.md`.
  - [x] `manual_test_artifacts/` removed from repository and confirmed in `.gitignore`.
  - [x] `README.md` refreshed with updated folder map, test, build, sign, and version instructions.
  - [x] Zero timing-based tests with hard limits remaining in `test/`.

### [Done] K6: Database Restore Transaction Optimization
- **Status**: Done
- **Owner**: Worker 6
- **Acceptance Criteria**:
  - [x] `BackupService._applyRestoreTransaction` pre-loads existing note and folder IDs into `Set<String>` for O(1) checks.
  - [x] Add-only semantics preserved: existing items skipped, missing inserted, never overwritten.
  - [x] Atomic database rollback on failure verified intact.
  - [x] 5,000-note host restore benchmark before and after documented (Baseline: 1382 ms -> Optimized: 846 ms).

### [Done] K5: Ephemeral In-Memory Search & Dynamic Updates
- **Status**: Done
- **Owner**: Worker 5
- **Acceptance Criteria**:
  - [x] App-bar search icon opens in-memory search in `LockedNotesListScreen`.
  - [x] Ephemeral search runs strictly in memory over decrypted titles and bodies while vault is unlocked, with 200 ms debounce.
  - [x] Search input field verified to have `keyboardType: TextInputType.text`, `enableSuggestions: false`, `autocorrect: false`, and `enableIMEPersonalizedLearning: false`.
  - [x] Hand-written Latin diacritic folding implemented without external dependencies.
  - [x] Search index and results purged on vault lock, app backgrounding, auto-lock timeout, and screen exit.
  - [x] Editing or deleting a locked note immediately updates headers and rebuilds search index.
  - [x] Host benchmark verifies 1,000 locked notes search completes in under 50 ms.

### [Done] K4: Title-Only Blurred Cards (Zero Body Leakage)
- **Status**: Done
- **Owner**: Worker 4
- **Acceptance Criteria**:
  - [x] `LockedNoteHeader` holds strictly `id`, `title`, and `updatedAt` (no note body, no `isPinned`, no `folderId`).
  - [x] In list and grid modes, cards display only title (localized "Untitled note" if empty), lock icon, and blurred placeholder of fixed generic bars.
  - [x] Note body text never enters the widget tree, render objects, or semantics/TalkBack tree.
  - [x] TalkBack announces "<title>, locked note, content hidden".
  - [x] Tapping a locked note decrypts on demand and navigates to `NoteEditorScreen`.

### [Done] K3: List / Grid View Layout & Persistence
- **Status**: Done
- **Owner**: Worker 3
- **Acceptance Criteria**:
  - [x] List/Grid layout toggle button implemented in `LockedNotesListScreen` app bar.
  - [x] 2-column grid layout implemented for locked notes.
  - [x] User layout preference persisted in `app_settings` (default: 'list').
  - [x] TalkBack label announces "Switch to grid" / "Switch to list".
  - [x] Responsive UI verified with font scale 1.5 and landscape orientation without clipping or overflow.

### [Done] K2: Vault Back Navigation Parity
- **Status**: Done
- **Owner**: Worker 2
- **Acceptance Criteria**:
  - [x] Shared `VaultBackScope` helper/widget created and integrated across all 5 vault screens (`VaultUnlockScreen`, `LockedNotesListScreen`, `VaultSetupScreen`, `VaultRecoveryScreen`, `VaultRecoveryKeyScreen`).
  - [x] Explicit back arrow (`/` when stack is empty) displayed and functional on `VaultUnlockScreen` and `LockedNotesListScreen`.
  - [x] System Back (`PopScope`) intercepted so user is never trapped or dropped out of the application.
  - [x] Multi-step flows (`VaultSetupScreen`, `VaultRecoveryScreen`, `VaultRecoveryKeyScreen`) step back cleanly and exit only from step 0 / baseStep.
  - [x] Navigating back to `/` preserves current vault state (unlocked stays unlocked, locked stays locked).
  - [x] Widget test suite verifies back navigation across all vault routes and resume-from-background behavior.

### [Done] K1: Crypto Regressions & Backward Compatibility
- **Status**: Done
- **Owner**: Worker 1
- **Acceptance Criteria**:
  - [x] Automated tests confirm HKDF RFC 5869 Test Case 3 (`salt: (0 octets)`) produces exact RFC 5869 OKM.
  - [x] Automated tests confirm HKDF-SHA256 with empty salt (`Uint8List(0)`) vs. 32 zero bytes (`Uint8List(32)`) produces identical output.
  - [x] Automated tests confirm pure-Dart `kdf_service.dart` and `recovery_key_service.dart` execute vault setup, recovery key derivation, and backup subkey derivation without `cryptography_flutter`.
  - [x] Automated test confirms `.llbackup` fixture created with pre-0.9.0 derivation method (`salt: Uint8List(0)` / pre-commit `1c3c41f`) successfully unwraps and restores payload via `BackupService.validateAndRestoreBackup`.
  - [x] All crypto tests pass (`test/hkdf_regression_test.dart`, `test/backup_crypto_test.dart`, `test/recovery_key_test.dart`).
  - [x] `flutter analyze` reports zero errors and zero warnings.

---

## Backlog Cards

*(No cards in Backlog)*
