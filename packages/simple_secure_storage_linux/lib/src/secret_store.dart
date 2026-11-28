import 'dart:convert' show jsonDecode, jsonEncode, utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:freedesktop_secret/freedesktop_secret.dart';
import 'package:simple_secure_storage_linux/src/file_keyring.dart';
import 'package:simple_secure_storage_linux/src/secret_portal.dart';

/// The key/value map stored by the plugin.
typedef StorageMap = Map<String, String>;

/// Stores the key/value map of the plugin.
abstract interface class SecretStore {
  /// Opens the store used by libsecret in the current environment.
  ///
  /// In a sandbox (Flatpak or Snap), libsecret stores the secrets in a [FileKeyring] protected by the
  /// [SecretPortal] if it is available. Otherwise, it uses the Secret Service. The same rules are applied
  /// here, so that data stored by previous versions of this plugin (based on libsecret) remains available.
  static Future<SecretStore> open({
    required String dataKey,
    Map<String, String>? environment,
  }) async {
    environment ??= Platform.environment;
    final bool isSandboxed = await File('/.flatpak-info').exists() || environment.containsKey('SNAP_NAME');
    if (isSandboxed) {
      final DBusClient bus = DBusClient.session();
      Uint8List? password;
      try {
        final SecretPortal portal = SecretPortal(bus);
        if (await portal.isAvailable()) {
          password = await portal.retrieveSecret();
        }
      } finally {
        await bus.close();
      }
      if (password != null) {
        final FileKeyring keyring = await FileKeyring.open(File(FileKeyring.defaultPath(environment)), password);
        final FileKeyringStore store = FileKeyringStore(keyring: keyring, dataKey: dataKey);
        await store.migrateFrom(() async => await SecretServiceStore.open(dataKey: dataKey));
        return store;
      }
    }
    return await SecretServiceStore.open(dataKey: dataKey);
  }

  /// Reads the stored map, along with its last modification date.
  Future<StoredMap?> read();

  /// Stores the [map].
  Future<void> write(StorageMap map);

  /// Releases the resources used by this store.
  Future<void> close();
}

/// A stored map.
class StoredMap {
  /// The map.
  final StorageMap map;

  /// The last modification date.
  final DateTime modified;

  /// Creates a new stored map instance.
  const StoredMap({
    required this.map,
    required this.modified,
  });

  /// Decodes the given [json].
  /// Older versions stored `null` when clearing the storage.
  static StorageMap decode(String json) => ((jsonDecode(json) as Map<String, Object?>?) ?? {}).cast();
}

/// Stores the map using the Secret Service API ([`org.freedesktop.secrets`](https://specifications.freedesktop.org/secret-service/latest-single/)).
class SecretServiceStore implements SecretStore {
  /// The Secret Service client.
  final SecretServiceClient _client;

  /// The storage identifier.
  final String _dataKey;

  /// Creates a new Secret Service store instance.
  SecretServiceStore._(this._client, this._dataKey);

  /// Opens a Secret Service store.
  static Future<SecretServiceStore> open({required String dataKey}) async {
    final SecretServiceClient client = SecretServiceClient();
    try {
      await client.initialize();
    } catch (_) {
      await client.close();
      rethrow;
    }
    return SecretServiceStore._(client, dataKey);
  }

  /// Returns the attributes used for storing and identifying secrets.
  ///
  /// These attributes must remain unchanged to preserve compatibility with secrets
  /// created by the previous GNOME libsecret-based implementation:
  /// https://github.com/Skyost/SimpleSecureStorage/blob/5940541cbb2a457a43735a6047434354c49bf77e/packages/simple_secure_storage_linux/linux/simple_secure_storage_linux_plugin.cc#L27-L36
  Map<String, String> get _attributes => {
    'xdg:schema': 'fr.skyost.SimpleSecureStorage',
    'data': _dataKey,
  };

  @override
  Future<StoredMap?> read() async {
    final SecretItem? item = await _client.lookupSecret(
      attributes: _attributes,
      duplicateStrategy: LookupSecretDuplicateStrategy.newestCreated,
    );
    return item == null ? null : StoredMap(map: StoredMap.decode(item.secretAsText()), modified: item.modified);
  }

  @override
  Future<void> write(StorageMap map) => _client.storeSecretText(
    attributes: _attributes,
    label: _dataKey,
    secret: jsonEncode(map),
    replace: true,
  );

  @override
  Future<void> close() => _client.close();
}

/// Stores the map in a libsecret [FileKeyring].
class FileKeyringStore implements SecretStore {
  /// The keyring.
  final FileKeyring _keyring;

  /// The storage identifier.
  final String _dataKey;

  /// Creates a new file keyring store instance.
  FileKeyringStore({
    required this._keyring,
    required this._dataKey,
  });

  /// Returns the attributes used for storing and identifying secrets.
  /// libsecret does not add the schema name to the attributes stored in files.
  Map<String, String> get _attributes => {
    'data': _dataKey,
  };

  /// Returns the attributes of the copy of the data replaced by [migrateFrom].
  Map<String, String> get backupAttributes => {
    'simple_secure_storage:replaced_by_migration': _dataKey,
  };

  /// Returns the attributes of the item telling that [migrateFrom] has been completed.
  Map<String, String> get _migrationAttributes => {
    'simple_secure_storage:migrated_from_secret_service': _dataKey,
  };

  @override
  Future<StoredMap?> read() async {
    final FileKeyringItem? item = await _keyring.lookup(_attributes);
    return item == null ? null : StoredMap(map: StoredMap.decode(utf8.decode(item.secret)), modified: item.modified);
  }

  @override
  Future<void> write(StorageMap map) async {
    await _keyring.store(
      attributes: _attributes,
      label: _dataKey,
      secret: Uint8List.fromList(utf8.encode(jsonEncode(map))),
    );
  }

  /// Imports the data that some versions of this plugin wrote to the Secret Service while being sandboxed,
  /// if it is more recent than the data of this store.
  ///
  /// The imported values are merged into the data of this store : keys missing from the Secret Service
  /// are kept. Indeed, an application may have only written some of its keys there (eg. values that it
  /// could recover by itself), and these keys must not evict the others.
  ///
  /// This only happens once : the Secret Service is never queried again after it has been read.
  /// Errors are ignored, so that the data of this store remains available. The migration will then be
  /// retried next time (eg. once the user has allowed this sandbox to access the Secret Service).
  Future<void> migrateFrom(Future<SecretStore> Function() openSecretService) async {
    if (await _keyring.lookup(_migrationAttributes) != null) {
      return;
    }
    SecretStore? secretService;
    try {
      secretService = await openSecretService();
      final StoredMap? imported = await secretService.read();
      if (imported != null) {
        final StoredMap? current = await read();
        if (current == null || imported.modified.isAfter(current.modified)) {
          final StorageMap merged = {...?current?.map, ...imported.map};
          if (current == null || !_equalMaps(current.map, merged)) {
            if (current != null) {
              // Keep a copy of the replaced data, as it is its last copy.
              await _keyring.store(
                attributes: backupAttributes,
                label: '$_dataKey (backup)',
                secret: Uint8List.fromList(utf8.encode(jsonEncode(current.map))),
              );
            }
            await write(merged);
          }
        }
      }
    } catch (_) {
      return;
    } finally {
      try {
        await secretService?.close();
      } catch (_) {}
    }
    await _keyring.store(
      attributes: _migrationAttributes,
      label: '$_dataKey (migration)',
      secret: Uint8List.fromList(utf8.encode('true')),
    );
  }

  /// Returns whether both maps have the same entries.
  static bool _equalMaps(StorageMap first, StorageMap second) => first.length == second.length && first.entries.every((entry) => second[entry.key] == entry.value);

  @override
  Future<void> close() async {}
}
