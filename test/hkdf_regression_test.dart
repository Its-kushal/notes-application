import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaflock/core/crypto/kdf_service.dart';
import 'package:leaflock/core/crypto/recovery_key_service.dart';
import 'package:leaflock/core/crypto/vault_service.dart';
import 'package:leaflock/core/database/app_database.dart';
import 'package:leaflock/features/backup/domain/backup_manifest.dart';
import 'package:leaflock/features/backup/services/backup_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List _hexDecode(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s+'), '');
  final result = Uint8List(clean.length ~/ 2);
  for (int i = 0; i < clean.length; i += 2) {
    result[i ~/ 2] = int.parse(clean.substring(i, i + 2), radix: 16);
  }
  return result;
}

String _hexEncode(List<int> bytes) {
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('RFC 5869 HKDF-SHA256 Test Vectors (Appendix A)', () {
    test('RFC 5869 Test Case 3: Zero-length salt (0 octets) and info (0 octets) produces exact OKM and PRK', () async {
      // RFC 5869 Appendix A.3: Test Case 3
      // Hash = SHA-256
      // IKM = 22 octets of 0x0b
      final ikm = Uint8List.fromList(List.filled(22, 0x0b));
      final salt = Uint8List(0); // 0 octets
      final info = Uint8List(0); // 0 octets
      const l = 42;

      const expectedPrkHex =
          '19ef24a32c717b167f33a91d6f648bdf96596776afdb6377ac434c1c293ccb04';
      const expectedOkmHex =
          '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8';

      // Verify PRK via HMAC-SHA256(key = salt, data = ikm) per RFC 5869 Section 2.2
      // When salt is not provided or empty, HashLen (32) zeroes are used
      final hmac = Hmac.sha256();
      final prkMac = await hmac.calculateMac(ikm, secretKey: SecretKey(salt));
      expect(
        _hexEncode(prkMac.bytes),
        equals(expectedPrkHex),
        reason: 'RFC 5869 Test Case 3 PRK mismatch with empty salt',
      );

      // Verify OKM via HKDF-SHA256
      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: l);
      final derivedKey = await hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: salt,
        info: info,
      );
      final okmBytes = await derivedKey.extractBytes();
      expect(
        _hexEncode(okmBytes),
        equals(expectedOkmHex),
        reason: 'RFC 5869 Test Case 3 OKM mismatch with empty salt',
      );
    });

    test('RFC 5869 Test Case 1: 13-octet salt and 10-octet info produces exact OKM and PRK', () async {
      // RFC 5869 Appendix A.1: Test Case 1
      final ikm = Uint8List.fromList(List.filled(22, 0x0b));
      final salt = _hexDecode('000102030405060708090a0b0c');
      final info = _hexDecode('f0f1f2f3f4f5f6f7f8f9');
      const l = 42;

      const expectedPrkHex =
          '077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5';
      const expectedOkmHex =
          '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865';

      final hmac = Hmac.sha256();
      final prkMac = await hmac.calculateMac(ikm, secretKey: SecretKey(salt));
      expect(_hexEncode(prkMac.bytes), equals(expectedPrkHex));

      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: l);
      final derivedKey = await hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: salt,
        info: info,
      );
      final okmBytes = await derivedKey.extractBytes();
      expect(_hexEncode(okmBytes), equals(expectedOkmHex));
    });

    test('RFC 5869 Test Case 2: 80-octet IKM, salt, info produces exact OKM and PRK', () async {
      // RFC 5869 Appendix A.2: Test Case 2
      final ikm = Uint8List.fromList(List.generate(80, (i) => i));
      final salt = Uint8List.fromList(List.generate(80, (i) => 0x60 + i));
      final info = Uint8List.fromList(List.generate(80, (i) => 0xb0 + i));
      const l = 82;

      const expectedPrkHex =
          '06a6b88c5853361a06104c9ceb35b45cef760014904671014a193f40c15fc244';
      const expectedOkmHex =
          'b11e398dc80327a1c8e7f78c596a49344f012eda2d4efad8a050cc4c19afa97c59045a99cac7827271cb41c65e590e09da3275600c2f09b8367793a9aca3db71cc30c58179ec3e87c14c01d5c1f3434f1d87';

      final hmac = Hmac.sha256();
      final prkMac = await hmac.calculateMac(ikm, secretKey: SecretKey(salt));
      expect(_hexEncode(prkMac.bytes), equals(expectedPrkHex));

      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: l);
      final derivedKey = await hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: salt,
        info: info,
      );
      final okmBytes = await derivedKey.extractBytes();
      expect(_hexEncode(okmBytes), equals(expectedOkmHex));
    });
  });

  group('HKDF-SHA256 Empty Salt vs 32 Zero Bytes Equivalence (Bug 0.9.0 Regression)', () {
    test('HKDF-SHA256 with empty salt (Uint8List(0)) vs 32 zero bytes (Uint8List(32)) yields identical OKM', () async {
      final ikm = Uint8List.fromList(List.filled(22, 0x0b));
      final emptySalt = Uint8List(0);
      final thirtyTwoZeros = Uint8List(32);
      final info = utf8.encode('test-info');
      const l = 32;

      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: l);

      final derivedEmpty = await hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: emptySalt,
        info: info,
      );
      final bytesEmpty = await derivedEmpty.extractBytes();

      final derivedZeros = await hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: thirtyTwoZeros,
        info: info,
      );
      final bytesZeros = await derivedZeros.extractBytes();

      expect(
        bytesEmpty,
        equals(bytesZeros),
        reason: 'Derivation with empty salt and 32 zero bytes must be strictly identical',
      );
    });

    test('RecoveryKeyService: deriveWrappingKey with salt=0 vs salt=32 zeroes is identical across 20 random keys', () async {
      final rng = Random(12345);
      for (int i = 0; i < 20; i++) {
        final keyBytes = Uint8List(16);
        for (int b = 0; b < 16; b++) {
          keyBytes[b] = rng.nextInt(256);
        }

        // Test with backupInfoString
        final keyEmptySaltBackup = await RecoveryKeyService.deriveWrappingKey(
          recoveryKeyBytes: keyBytes,
          salt: Uint8List(0),
          infoString: RecoveryKeyService.backupInfoString,
        );
        final keyThirtyTwoZerosBackup =
            await RecoveryKeyService.deriveWrappingKey(
              recoveryKeyBytes: keyBytes,
              salt: Uint8List(32),
              infoString: RecoveryKeyService.backupInfoString,
            );
        expect(
          keyEmptySaltBackup,
          equals(keyThirtyTwoZerosBackup),
          reason:
              'Iteration $i backup subkey mismatch between 0 and 32 zero bytes salt',
        );

        // Test with vaultInfoString
        final keyEmptySaltVault = await RecoveryKeyService.deriveWrappingKey(
          recoveryKeyBytes: keyBytes,
          salt: Uint8List(0),
          infoString: RecoveryKeyService.vaultInfoString,
        );
        final keyThirtyTwoZerosVault =
            await RecoveryKeyService.deriveWrappingKey(
              recoveryKeyBytes: keyBytes,
              salt: Uint8List(32),
              infoString: RecoveryKeyService.vaultInfoString,
            );
        expect(
          keyEmptySaltVault,
          equals(keyThirtyTwoZerosVault),
          reason:
              'Iteration $i vault key mismatch between 0 and 32 zero bytes salt',
        );

        // Verify deriveBackupSubkey matches pre-0.9.0 derivation (salt: Uint8List(0))
        final backupSubkey = await RecoveryKeyService.deriveBackupSubkey(
          keyBytes,
        );
        expect(
          backupSubkey,
          equals(keyEmptySaltBackup),
          reason:
              'Iteration $i deriveBackupSubkey must equal pre-0.9.0 salt: Uint8List(0) derivation',
        );
      }
    });
  });

  group('Pure-Dart Cryptographic Operations (Zero cryptography_flutter reliance)', () {
    test('NativeKdfService fallback operates purely in Dart when platform channel fails', () async {
      final kdfService = NativeKdfService();
      final salt = Uint8List.fromList(List.generate(16, (i) => i));

      // In host test environment, MethodChannel throws MissingPluginException.
      // NativeKdfService must catch this and gracefully fall back to pure-Dart Pbkdf2.
      final derivedKey = await kdfService.deriveKey(
        secret: 'pure_dart_test_password',
        salt: salt,
        iterations: 10, // low iteration count for test speed
        keyLength: 32,
      );

      expect(derivedKey.length, equals(32));

      // Verify deterministic derivation with pure-Dart Pbkdf2
      final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: 10,
        bits: 256,
      );
      final expected = await pbkdf2.deriveKey(
        secretKey: SecretKey(utf8.encode('pure_dart_test_password')),
        nonce: salt,
      );
      final expectedBytes = await expected.extractBytes();
      expect(derivedKey, equals(Uint8List.fromList(expectedBytes)));
    });

    test(
      'RecoveryKeyService wrap and unwrap round-trip succeeds in pure Dart',
      () async {
        final vaultKey = Uint8List.fromList(List.generate(32, (i) => 255 - i));
        final recoveryKeyBytes = Uint8List.fromList(
          List.generate(16, (i) => i * 7 % 256),
        );
        final salt = Uint8List.fromList(List.generate(16, (i) => i * 3 % 256));
        final iv = Uint8List.fromList(List.generate(12, (i) => i + 1));

        final wrappedBox = await RecoveryKeyService.wrapVaultKey(
          vaultKey: vaultKey,
          recoveryKeyBytes: recoveryKeyBytes,
          salt: salt,
          iv: iv,
        );

        expect(wrappedBox.cipherText.length, equals(32));
        expect(wrappedBox.mac.bytes.length, equals(16));

        final unwrappedKey = await RecoveryKeyService.unwrapVaultKey(
          wrappedVaultKey: Uint8List.fromList(wrappedBox.cipherText),
          iv: iv,
          tag: Uint8List.fromList(wrappedBox.mac.bytes),
          recoveryKeyBytes: recoveryKeyBytes,
          salt: salt,
        );

        expect(unwrappedKey, equals(vaultKey));
      },
    );

    test('RecoveryKeyService wrong recovery key throws RecoveryKeyAuthException in pure Dart', () async {
      final vaultKey = Uint8List(32);
      final recoveryKeyBytes = Uint8List(16);
      final wrongKeyBytes = Uint8List.fromList(List.filled(16, 1));
      final salt = Uint8List(16);
      final iv = Uint8List(12);

      final box = await RecoveryKeyService.wrapVaultKey(
        vaultKey: vaultKey,
        recoveryKeyBytes: recoveryKeyBytes,
        salt: salt,
        iv: iv,
      );

      expect(
        () async => await RecoveryKeyService.unwrapVaultKey(
          wrappedVaultKey: Uint8List.fromList(box.cipherText),
          iv: iv,
          tag: Uint8List.fromList(box.mac.bytes),
          recoveryKeyBytes: wrongKeyBytes,
          salt: salt,
        ),
        throwsA(isA<RecoveryKeyAuthException>()),
      );
    });

    test('VaultService executes vault setup and unlock with pure-Dart KDF fallback', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'leaf_lock_kdf_test_',
      );
      final dbPath = '${tempDir.path}/vault_test.db';
      final appDb = AppDatabase(
        customFactory: databaseFactoryFfi,
        customPath: dbPath,
      );
      await appDb.initialize(overridePassword: 'test_db_password');

      try {
        final vaultService = VaultService(
          appDatabase: appDb,
          kdfService: const FakeKdfService(testIterations: 1),
        );

        final recoveryKeyStr = RecoveryKeyService.generateKey();
        await vaultService.setupVault(
          secret: '1234',
          credentialType: CredentialType.pin,
          recoveryKeyString: recoveryKeyStr,
          iterations: 1,
        );

        expect(await vaultService.hasVault(), isTrue);
        expect(vaultService.isUnlocked, isTrue);

        final vaultKey = vaultService.vaultKey;
        expect(vaultKey, isNotNull);
        expect(vaultKey!.length, equals(32));

        // Lock vault
        vaultService.lockVault();
        expect(vaultService.isUnlocked, isFalse);

        // Unlock vault with PIN
        await vaultService.unlockVault('1234');
        expect(vaultService.isUnlocked, isTrue);
        expect(vaultService.vaultKey, equals(vaultKey));
      } finally {
        await appDb.close();
        try {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        } catch (_) {}
      }
    });
  });

  group('Backward Compatibility with pre-0.9.0 .llbackup archives', () {
    late Directory tempDir;
    late AppDatabase appDb;
    late BackupService backupService;
    late String dbPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'leaf_lock_backward_compat_test_',
      );
      dbPath = '${tempDir.path}/compat_test.db';
      appDb = AppDatabase(
        customFactory: databaseFactoryFfi,
        customPath: dbPath,
      );
      await appDb.initialize(overridePassword: 'test_compat_password');
      backupService = BackupService(appDatabase: appDb);
    });

    tearDown(() async {
      await appDb.close();
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    });

    test('pre-0.9.0 .llbackup fixture encrypted with salt: Uint8List(0) decrypts and restores seamlessly', () async {
      // 1. Generate standard 28-char paper recovery key
      final paperRecoveryKey = RecoveryKeyService.generateKey();
      final rootKeyBytes = RecoveryKeyService.decodeKey(paperRecoveryKey);

      // 2. Derive backup subkey using the PRE-0.9.0 method (commit 1c3c41f prior: salt = Uint8List(0))
      final pre090BackupSubkey = await RecoveryKeyService.deriveWrappingKey(
        recoveryKeyBytes: rootKeyBytes,
        salt: Uint8List(0), // Pre-0.9.0 empty salt
        infoString: RecoveryKeyService.backupInfoString,
        keyLength: 32,
      );

      // 3. Create sample manifest with pre-0.9.0 notes and folders
      final manifest = BackupManifest(
        schemaVersion: 1,
        appVersion: '0.8.9', // Pre-0.9.0 app version
        createdAt: 1700000000000,
        folders: [
          {
            'id': 'folder-pre-090',
            'name': 'Pre-0.9.0 Folder',
            'color': 4283215696,
            'created_at': 1700000000000,
            'updated_at': 1700000000000,
          },
        ],
        notes: [
          {
            'id': 'note-pre-090-1',
            'title': 'Pre-0.9.0 Note Title',
            'body': 'This note was encrypted with pre-0.9.0 HKDF derivation (salt: Uint8List(0)).',
            'checklist_json': null,
            'is_checklist_mode': 0,
            'folder_id': 'folder-pre-090',
            'color_label': 1,
            'is_pinned': 1,
            'is_archived': 0,
            'is_locked': 0,
            'trashed_at': null,
            'encrypted_payload': null,
            'payload_iv': null,
            'payload_tag': null,
            'payload_format_version': 1,
            'created_at': 1700000000000,
            'updated_at': 1700000000000,
            'word_count': 11,
          },
          {
            'id': 'note-pre-090-2',
            'title': 'Second Pre-0.9.0 Note',
            'body': 'Second note content for verifying multi-entity restore.',
            'checklist_json': null,
            'is_checklist_mode': 0,
            'folder_id': 'folder-pre-090',
            'color_label': 0,
            'is_pinned': 0,
            'is_archived': 0,
            'is_locked': 0,
            'trashed_at': null,
            'encrypted_payload': null,
            'payload_iv': null,
            'payload_tag': null,
            'payload_format_version': 1,
            'created_at': 1700000001000,
            'updated_at': 1700000001000,
            'word_count': 8,
          },
        ],
        vaultMetadata: null,
        settings: {'theme_mode': 'system'},
      );

      final manifestBytes = Uint8List.fromList(
        utf8.encode(manifest.toJsonString()),
      );

      // 4. Encrypt container using the pre-0.9.0 subkey
      final pre090ContainerBytes = await BackupService.encryptManifestToBytes(
        manifestBytes: manifestBytes,
        backupSubkey: pre090BackupSubkey,
      );

      // Verify container format
      expect(pre090ContainerBytes.length, greaterThan(33 + 16));
      expect(
        pre090ContainerBytes.sublist(0, 4),
        equals(BackupService.magicBytes),
      );
      expect(
        pre090ContainerBytes[4],
        equals(BackupService.currentFormatVersion),
      );

      // 5. Verify decryptContainerToManifest successfully decrypts using current production code
      final decryptedManifest = await BackupService.decryptContainerToManifest(
        containerBytes: pre090ContainerBytes,
        recoveryKeyString: paperRecoveryKey,
      );
      expect(decryptedManifest.folders.length, equals(1));
      expect(decryptedManifest.folders.first['id'], equals('folder-pre-090'));
      expect(decryptedManifest.notes.length, equals(2));
      expect(
        decryptedManifest.notes.first['title'],
        equals('Pre-0.9.0 Note Title'),
      );

      // 6. Verify validateAndRestoreBackup restores payload into SQLite database
      final summary = await backupService.validateAndRestoreBackup(
        fileBytes: pre090ContainerBytes,
        recoveryKeyString: paperRecoveryKey,
      );

      expect(summary.addedFolders, equals(1));
      expect(summary.skippedFolders, equals(0));
      expect(summary.addedNotes, equals(2));
      expect(summary.skippedNotes, equals(0));

      // Verify entities are genuinely in database
      final db = appDb.database;
      final folderRows = await db.query(
        'folders',
        where: 'id = ?',
        whereArgs: ['folder-pre-090'],
      );
      expect(folderRows.length, equals(1));
      expect(folderRows.first['name'], equals('Pre-0.9.0 Folder'));

      final noteRows = await db.query(
        'notes',
        where: 'id = ?',
        whereArgs: ['note-pre-090-1'],
      );
      expect(noteRows.length, equals(1));
      expect(noteRows.first['title'], equals('Pre-0.9.0 Note Title'));
      expect(
        noteRows.first['body'],
        equals(
          'This note was encrypted with pre-0.9.0 HKDF derivation (salt: Uint8List(0)).',
        ),
      );
      expect(noteRows.first['folder_id'], equals('folder-pre-090'));

      final note2Rows = await db.query(
        'notes',
        where: 'id = ?',
        whereArgs: ['note-pre-090-2'],
      );
      expect(note2Rows.length, equals(1));
      expect(note2Rows.first['title'], equals('Second Pre-0.9.0 Note'));
    });

    test('tampered pre-0.9.0 container fails AES-GCM MAC verification and throws BackupSecurityException', () async {
      final paperRecoveryKey = RecoveryKeyService.generateKey();
      final rootKeyBytes = RecoveryKeyService.decodeKey(paperRecoveryKey);

      final pre090BackupSubkey = await RecoveryKeyService.deriveWrappingKey(
        recoveryKeyBytes: rootKeyBytes,
        salt: Uint8List(0),
        infoString: RecoveryKeyService.backupInfoString,
        keyLength: 32,
      );

      final manifest = BackupManifest(
        schemaVersion: 1,
        appVersion: '0.8.9',
        createdAt: 1700000000000,
        folders: [],
        notes: [],
        vaultMetadata: null,
        settings: {},
      );

      final containerBytes = await BackupService.encryptManifestToBytes(
        manifestBytes: Uint8List.fromList(utf8.encode(manifest.toJsonString())),
        backupSubkey: pre090BackupSubkey,
      );

      // Tamper with payload byte
      final tamperedBytes = Uint8List.fromList(containerBytes);
      tamperedBytes[40] ^= 0xFF;

      expect(
        () async => await backupService.validateAndRestoreBackup(
          fileBytes: tamperedBytes,
          recoveryKeyString: paperRecoveryKey,
        ),
        throwsA(isA<BackupSecurityException>()),
      );
    });
  });
}
