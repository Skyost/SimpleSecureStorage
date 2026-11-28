import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_secure_storage_linux/src/file_keyring.dart';
import 'package:simple_secure_storage_linux/src/gvariant.dart';
import 'package:simple_secure_storage_linux/src/secret_store.dart';

/// The master password used by the tests.
const String _password = 'test-master-password';

/// Whether `secret-tool` (libsecret) is available.
final bool _hasSecretTool = Process.runSync('sh', ['-c', 'command -v secret-tool']).exitCode == 0;

/// Runs `secret-tool` with the libsecret file backend on the given [file].
Future<ProcessResult> _secretTool(File file, List<String> arguments, {String? input}) async {
  final Process process = await Process.start(
    'secret-tool',
    arguments,
    environment: {
      'SECRET_BACKEND': 'file',
      'SECRET_FILE_TEST_PATH': file.path,
      'SECRET_FILE_TEST_PASSWORD': _password,
    },
  );
  if (input != null) {
    process.stdin.write(input);
  }
  await process.stdin.close();
  final String stdout = await process.stdout.transform(utf8.decoder).join();
  final String stderr = await process.stderr.transform(utf8.decoder).join();
  return ProcessResult(process.pid, await process.exitCode, stdout, stderr);
}

/// Opens the keyring [file] with the test password.
Future<FileKeyring> _open(File file) => FileKeyring.open(file, Uint8List.fromList(utf8.encode(_password)));

/// A fake store, used as the Secret Service.
class _FakeStore implements SecretStore {
  /// The stored map.
  StoredMap? stored;

  /// The error thrown when reading.
  Object? error;

  /// The number of reads.
  int reads = 0;

  /// Creates a new fake store instance.
  _FakeStore({this.stored, this.error});

  @override
  Future<StoredMap?> read() async {
    reads++;
    if (error != null) {
      throw error!;
    }
    return stored;
  }

  @override
  Future<void> write(StorageMap map) async => stored = StoredMap(map: map, modified: DateTime.now());

  @override
  Future<void> close() async {}
}

void main() {
  late Directory directory;
  late File file;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('simple_secure_storage_linux_test');
    file = File('${directory.path}/keyrings/default.keyring');
  });

  tearDown(() => directory.delete(recursive: true));

  group('GVariant', () {
    test('serializes containers in normal form', () {
      // Values computed with GLib (`g_variant_get_data`).
      expect(const GVariantArray(GVariantString()).encode(['a', 'bc']), [0x61, 0, 0x62, 0x63, 0, 2, 5]);
      expect(const GVariantStruct([GVariantString(), GVariantUint32()]).encode(['a', 1]), [0x61, 0, 0, 0, 1, 0, 0, 0, 2]);
      expect(
        const GVariantStruct([GVariantUint32(), GVariantArray(GVariantByte())]).encode([
          1,
          Uint8List.fromList([7, 8]),
        ]),
        [1, 0, 0, 0, 7, 8],
      );
    });

    test('decodes what it encodes', () {
      const GVariantType type = GVariantStruct([
        GVariantArray(GVariantStruct([GVariantString(), GVariantString()])),
        GVariantString(),
        GVariantUint64(),
        GVariantUint64(),
        GVariantArray(GVariantByte()),
      ]);
      final List<Object> value = [
        [
          ['data', 'x' * 300],
          ['other', 'é'],
        ],
        'label',
        1764323456,
        1764323457,
        Uint8List.fromList(List.generate(70000, (i) => i % 256)),
      ];
      expect(type.decode(type.encode(value)), value);
    });
  });

  group('libsecret compatibility', () {
    test('reads the items stored by libsecret', () async {
      await file.parent.create(recursive: true);
      expect((await _secretTool(file, ['store', '--label=App', 'data', 'fr.skyost.App'], input: '{"key":"value"}')).exitCode, 0);
      expect((await _secretTool(file, ['store', '--label=Other', 'explanation', 'warmup'], input: 'The meaning of life')).exitCode, 0);

      final FileKeyring keyring = await _open(file);
      final FileKeyringItem? item = await keyring.lookup({'data': 'fr.skyost.App'});
      expect(item, isNotNull);
      expect(utf8.decode(item!.secret), '{"key":"value"}');
      expect(item.label, 'App');
      expect(item.attributes, {'data': 'fr.skyost.App'});
      expect(await keyring.lookup({'data': 'fr.skyost.Missing'}), isNull);
    }, skip: !_hasSecretTool);

    test('writes items that libsecret can read, keeping the other items', () async {
      await file.parent.create(recursive: true);
      expect((await _secretTool(file, ['store', '--label=Other', 'explanation', 'warmup'], input: 'The meaning of life')).exitCode, 0);
      expect((await _secretTool(file, ['store', '--label=App', 'data', 'fr.skyost.App'], input: 'old')).exitCode, 0);

      final FileKeyring keyring = await _open(file);
      await keyring.store(attributes: {'data': 'fr.skyost.App'}, label: 'App', secret: Uint8List.fromList(utf8.encode('{"key":"é"}')));

      expect((await _secretTool(file, ['lookup', 'data', 'fr.skyost.App'])).stdout, '{"key":"é"}');
      expect((await _secretTool(file, ['lookup', 'explanation', 'warmup'])).stdout, 'The meaning of life');
      expect((await file.stat()).mode & 0x1ff, 0x180);
    }, skip: !_hasSecretTool);

    test('creates keyrings that libsecret can read', () async {
      final FileKeyring keyring = await _open(file);
      await keyring.store(attributes: {'data': 'fr.skyost.App'}, label: 'App', secret: Uint8List.fromList(utf8.encode('created')));

      expect((await _secretTool(file, ['lookup', 'data', 'fr.skyost.App'])).stdout, 'created');
    }, skip: !_hasSecretTool);
  });

  group('locking', () {
    test('waits for the libsecret lock held by another process', () async {
      await file.parent.create(recursive: true);
      final Process holder = await Process.start('flock', ['${file.path}.lock', 'sleep', '1']);
      await Future.delayed(const Duration(milliseconds: 200));
      final Stopwatch stopwatch = Stopwatch()..start();
      final FileKeyring keyring = await _open(file);
      await keyring.store(attributes: {'data': 'fr.skyost.App'}, label: 'App', secret: Uint8List.fromList(utf8.encode('locked')));
      expect(stopwatch.elapsedMilliseconds, greaterThan(500));
      expect(await holder.exitCode, 0);
      expect(utf8.decode((await keyring.lookup({'data': 'fr.skyost.App'}))!.secret), 'locked');
    }, skip: Process.runSync('sh', ['-c', 'command -v flock']).exitCode != 0);

    test('runs concurrent changes one at a time', () async {
      final FileKeyring keyring = await _open(file);
      await Future.wait([
        for (int i = 0; i < 5; i++) keyring.store(attributes: {'data': 'item$i'}, label: 'Item $i', secret: Uint8List.fromList([i])),
      ]);
      final FileKeyring reopened = await _open(file);
      for (int i = 0; i < 5; i++) {
        expect((await reopened.lookup({'data': 'item$i'}))!.secret, [i]);
      }
    });
  });

  group('migration', () {
    Future<FileKeyringStore> createStore({StorageMap? map}) async {
      final FileKeyringStore store = FileKeyringStore(keyring: await _open(file), dataKey: 'fr.skyost.App');
      if (map != null) {
        await store.write(map);
      }
      return store;
    }

    test('imports more recent Secret Service data only once', () async {
      final FileKeyringStore store = await createStore(map: {'salt': 'old'});
      final _FakeStore secretService = _FakeStore(
        stored: StoredMap(map: {'salt': 'new'}, modified: DateTime.now().add(const Duration(minutes: 1))),
      );
      await store.migrateFrom(() async => secretService);
      expect((await store.read())!.map, {'salt': 'new'});
      final FileKeyringItem? backup = await (await _open(file)).lookup(store.backupAttributes);
      expect(utf8.decode(backup!.secret), '{"salt":"old"}');

      secretService.stored = StoredMap(map: {'salt': 'newer'}, modified: DateTime.now().add(const Duration(minutes: 2)));
      await store.migrateFrom(() async => secretService);
      expect((await (await createStore()).read())!.map, {'salt': 'new'});
      expect(secretService.reads, 1);
    });

    test('keeps the keyring data when it is more recent', () async {
      final FileKeyringStore store = await createStore(map: {'salt': 'current'});
      await store.migrateFrom(
        () async => _FakeStore(
          stored: StoredMap(map: {'salt': 'stale'}, modified: DateTime(2020)),
        ),
      );
      expect((await store.read())!.map, {'salt': 'current'});
      expect(await (await _open(file)).lookup(store.backupAttributes), isNull);
    });

    test('imports the Secret Service data into an empty keyring', () async {
      final FileKeyringStore store = await createStore();
      await store.migrateFrom(
        () async => _FakeStore(
          stored: StoredMap(map: {'salt': 'imported'}, modified: DateTime(2020)),
        ),
      );
      expect((await store.read())!.map, {'salt': 'imported'});
    });

    test('merges the Secret Service data, keeping the keys it does not have', () async {
      final FileKeyringStore store = await createStore(map: {'salt': 'salt', 'derivedKey': 'key', 'signature': 'signature'});
      await store.migrateFrom(
        () async => _FakeStore(
          stored: StoredMap(map: {'salt': 'salt', 'session': 'new'}, modified: DateTime.now().add(const Duration(minutes: 1))),
        ),
      );
      expect((await store.read())!.map, {'salt': 'salt', 'derivedKey': 'key', 'signature': 'signature', 'session': 'new'});
      final FileKeyringItem? backup = await (await _open(file)).lookup(store.backupAttributes);
      expect(utf8.decode(backup!.secret), '{"salt":"salt","derivedKey":"key","signature":"signature"}');
    });

    test('does not change the keyring when the Secret Service data is already there', () async {
      final FileKeyringStore store = await createStore(map: {'salt': 'salt', 'derivedKey': 'key'});
      final DateTime modified = (await store.read())!.modified;
      await store.migrateFrom(
        () async => _FakeStore(
          stored: StoredMap(map: {'salt': 'salt'}, modified: DateTime.now().add(const Duration(minutes: 1))),
        ),
      );
      expect((await store.read())!.modified, modified);
      expect(await (await _open(file)).lookup(store.backupAttributes), isNull);
    });

    test('retries after any error, until the Secret Service has been read', () async {
      final FileKeyringStore store = await createStore(map: {'salt': 'current'});
      final _FakeStore secretService = _FakeStore(
        error: DBusAccessDeniedException(DBusMethodErrorResponse.accessDenied('An AppArmor policy prevents this sender from sending this message.')),
      );
      await store.migrateFrom(() async => secretService);
      secretService.error = DBusServiceUnknownException(DBusMethodErrorResponse('org.freedesktop.DBus.Error.ServiceUnknown'));
      await store.migrateFrom(() async => secretService);
      secretService.error = Exception('Prompt dismissed');
      await store.migrateFrom(() async => secretService);
      expect((await store.read())!.map, {'salt': 'current'});

      secretService
        ..error = null
        ..stored = StoredMap(map: {'salt': 'granted'}, modified: DateTime.now().add(const Duration(minutes: 1)));
      await store.migrateFrom(() async => secretService);
      await store.migrateFrom(() async => secretService);
      expect(secretService.reads, 4);
      expect((await store.read())!.map, {'salt': 'granted'});
    });

    test('marks the migration as done when the Secret Service is empty', () async {
      final FileKeyringStore store = await createStore(map: {'salt': 'current'});
      final _FakeStore secretService = _FakeStore();
      await store.migrateFrom(() async => secretService);
      await store.migrateFrom(() async => secretService);
      expect(secretService.reads, 1);
    });
  });
}
