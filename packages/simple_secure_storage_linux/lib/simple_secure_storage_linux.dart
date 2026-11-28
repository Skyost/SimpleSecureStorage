import 'package:simple_secure_storage_linux/src/secret_store.dart';
import 'package:simple_secure_storage_platform_interface/simple_secure_storage_platform_interface.dart';

/// Linux implementation of [SimpleSecureStoragePlatform].
///
/// Like libsecret, it uses the Secret Service API ([`org.freedesktop.secrets`](https://specifications.freedesktop.org/secret-service/latest-single/)),
/// except in a sandbox (Flatpak or Snap) where it uses a keyring file protected by the
/// [Secret portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Secret.html).
class SimpleSecureStorageLinux extends SimpleSecureStoragePlatform {
  /// Registers this class as the default instance of [SimpleSecureStoragePlatform].
  static void registerWith() => SimpleSecureStoragePlatform.instance = SimpleSecureStorageLinux();

  /// The underlying store.
  SecretStore? _store;

  /// Returns the store or throws if uninitialized.
  SecretStore get _requireStore =>
      _store ??
      (throw StateError(
        'SimpleSecureStorage must be initialized before accessing storage.',
      ));

  /// Optional prefix applied to all storage keys.
  ///
  /// Loaded from [InitializationOptions.prefix] during [initialize] and used to
  /// namespace keys within the underlying storage map.
  String? _prefix;
  String _applyPrefix(String key) => '${_prefix ?? ''}$key';

  /// Reads and decodes the stored key/value map.
  Future<StorageMap> _readStorageMap() async => (await _requireStore.read())?.map ?? {};

  /// Encodes and stores the key/value map.
  Future<void> _writeStorageMap(StorageMap map) => _requireStore.write(map);

  @override
  Future<void> initialize(InitializationOptions options) async {
    _prefix = options.prefix;

    var app = options.appName ?? 'Simple Secure Storage';

    if (options.namespace != null) {
      app = '${options.namespace}.$app';
    }

    final SecretStore store = await SecretStore.open(dataKey: app.replaceAll(' ', ''));
    await _store?.close();
    _store = store;
  }

  /// Clears all values.
  @override
  Future<void> clear() => _writeStorageMap({});

  /// Deletes the value associated to the given [key].
  @override
  Future<void> delete(String key) async {
    final map = await _readStorageMap();
    map.remove(_applyPrefix(key));

    await _writeStorageMap(map);
  }

  /// Returns whether the secure storage has the given [key].
  @override
  Future<bool> has(String key) async {
    final map = await _readStorageMap();
    return map.containsKey(_applyPrefix(key));
  }

  /// Lists all key/value pairs.
  @override
  Future<Map<String, String>> list() async {
    final map = await _readStorageMap();
    final prefix = _prefix;

    if (prefix == null || prefix.isEmpty) {
      return map;
    }

    return map.map(
      (key, value) => MapEntry(key.substring(prefix.length), value),
    );
  }

  /// Returns the value of the given [key].
  @override
  Future<String?> read(String key) async {
    final map = await _readStorageMap();
    return map[_applyPrefix(key)];
  }

  /// Writes the [value] so that it corresponds to the [key].
  @override
  Future<void> write(String key, String value) async {
    final map = await _readStorageMap();
    map[_applyPrefix(key)] = value;

    await _writeStorageMap(map);
  }
}
