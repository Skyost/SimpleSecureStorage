import 'dart:convert' show utf8;
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:cipherlib/cipherlib.dart';
import 'package:hashlib/hashlib.dart';
import 'package:simple_secure_storage_linux/src/gvariant.dart';

/// A keyring file, as written by the libsecret file backend.
///
/// In a sandbox (Flatpak or Snap), libsecret does not talk to the Secret Service. Instead, it stores the
/// secrets in `$XDG_DATA_HOME/keyrings/default.keyring`, encrypted with a master password provided by the
/// [Secret portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Secret.html).
/// This class reads and writes this format, so that data stored by libsecret remains available.
///
/// See [`secret-file-collection.c`](https://gitlab.gnome.org/GNOME/libsecret/-/blob/0.21.4/libsecret/secret-file-collection.c).
class FileKeyring {
  /// The file header.
  static final Uint8List _header = Uint8List.fromList('GnomeKeyring\n\r\u0000\n'.codeUnits);

  /// The supported major version.
  static const int _majorVersion = 1;

  /// The supported minor version.
  static const int _minorVersion = 0;

  /// The salt size of new keyrings.
  static const int _saltSize = 32;

  /// The key derivation iteration count of new keyrings.
  static const int _iterationCount = 100000;

  /// The derived key size (AES-128).
  static const int _keySize = 16;

  /// The cipher block and IV size.
  static const int _blockSize = 16;

  /// The HMAC-SHA256 size.
  static const int _macSize = 32;

  /// `(uayutua(a{say}ay))`.
  static const GVariantType _fileType = GVariantStruct([
    GVariantUint32(),
    GVariantArray(GVariantByte()),
    GVariantUint32(),
    GVariantUint64(),
    GVariantUint32(),
    GVariantArray(_encryptedItemType),
  ]);

  /// `(a{say}ay)`.
  static const GVariantType _encryptedItemType = GVariantStruct([
    _hashedAttributesType,
    GVariantArray(GVariantByte()),
  ]);

  /// `a{say}`.
  static const GVariantType _hashedAttributesType = GVariantArray(GVariantStruct([GVariantString(), GVariantArray(GVariantByte())]));

  /// `(a{ss}sttay)`.
  static const GVariantType _itemType = GVariantStruct([
    GVariantArray(GVariantStruct([GVariantString(), GVariantString()])),
    GVariantString(),
    GVariantUint64(),
    GVariantUint64(),
    GVariantArray(GVariantByte()),
  ]);

  /// The keyring file.
  final File file;

  /// The master password.
  final Uint8List _password;

  /// The random generator used for salts and IVs.
  final Random _random;

  /// The key derivation salt.
  Uint8List _salt = Uint8List(0);

  /// The key derivation iteration count.
  int _iterations = _iterationCount;

  /// The derived key.
  Uint8List _key = Uint8List(0);

  /// The salt and iteration count used to derive [_key].
  (String, int)? _keyParameters;

  /// The usage count.
  int _usageCount = 0;

  /// The encrypted items.
  List<_EncryptedItem> _items = [];

  /// The last known modification date of [file].
  DateTime? _fileModified;

  /// Creates a new file keyring instance.
  FileKeyring._({
    required this.file,
    required this._password,
    Random? random,
  }) : _random = random ?? Random.secure();

  /// Opens the keyring stored in [file], using the given master [password].
  /// The keyring is created in memory if the file does not exist.
  static Future<FileKeyring> open(File file, Uint8List password, {Random? random}) async {
    final FileKeyring keyring = FileKeyring._(file: file, password: password, random: random);
    await keyring._load();
    return keyring;
  }

  /// Returns the path of the default keyring of the current user, as used by libsecret.
  static String defaultPath(Map<String, String> environment) {
    final String? dataHome = environment['XDG_DATA_HOME'];
    final String dataDirectory = dataHome == null || dataHome.isEmpty ? '${environment['HOME']}/.local/share' : dataHome;
    return '$dataDirectory/keyrings/default.keyring';
  }

  /// The pending operations, so that they are run one at a time.
  Future<void> _pending = Future.value();

  /// Runs the [action] once the pending operations are completed.
  Future<T> _synchronized<T>(Future<T> Function() action) {
    final Future<T> result = _pending.then((_) => action());
    _pending = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Runs the [action] while holding the keyring lock, after having reloaded the [file].
  ///
  /// Recent libsecret versions take an exclusive `flock` on `default.keyring.lock` before modifying the
  /// keyring. The same lock is taken here, so that no change can be lost.
  Future<T> _transaction<T>(Future<T> Function() action) => _synchronized(() async {
    await file.parent.create(recursive: true);
    final _FileLock lock = await _FileLock.acquire('${file.path}.lock');
    try {
      await _load();
      return await action();
    } finally {
      lock.release();
    }
  });

  /// Reloads the keyring if [file] has been changed by another process.
  Future<void> _ensureUpToDate() async {
    final DateTime? modified = await _lastModified();
    if (modified != _fileModified) {
      await _load();
    }
  }

  /// Returns the modification date of [file].
  Future<DateTime?> _lastModified() async {
    try {
      return await file.lastModified();
    } on FileSystemException {
      return null;
    }
  }

  /// Loads the [file] content.
  Future<void> _load() async {
    _fileModified = await _lastModified();
    if (_fileModified == null) {
      // The keyring has not been written yet (or has been deleted) : keep the parameters of the new one.
      if (_keyParameters == null) {
        _salt = _randomBytes(_saltSize);
        _iterations = _iterationCount;
      }
      _usageCount = 0;
      _items = [];
    } else {
      final Uint8List contents = await file.readAsBytes();
      if (contents.length < _header.length + 2 || !_equals(Uint8List.sublistView(contents, 0, _header.length), _header)) {
        throw const FormatException('Keyring file header mismatch.');
      }
      if (contents[_header.length] != _majorVersion || contents[_header.length + 1] != _minorVersion) {
        throw const FormatException('Keyring file version mismatch.');
      }
      final List<Object> values = _fileType.decode(Uint8List.fromList(Uint8List.sublistView(contents, _header.length + 2))) as List<Object>;
      _salt = values[1] as Uint8List;
      _iterations = values[2] as int;
      _usageCount = values[4] as int;
      _items = [
        for (final Object item in values[5] as List<Object>) _EncryptedItem.fromValue(item as List<Object>),
      ];
    }
    final (String, int) keyParameters = (String.fromCharCodes(_salt), _iterations);
    if (_keyParameters != keyParameters) {
      _key = await _deriveKey(_password, _salt, _iterations);
      _keyParameters = keyParameters;
    }
  }

  /// Returns the first item matching all the given [attributes], like libsecret does.
  Future<FileKeyringItem?> lookup(Map<String, String> attributes) => _synchronized(() async {
    await _ensureUpToDate();
    for (final _EncryptedItem item in _items) {
      if (_matches(item, attributes)) {
        return _decrypt(item);
      }
    }
    return null;
  });

  /// Stores the [secret], replacing the item that has exactly the same [attributes].
  Future<void> store({
    required Map<String, String> attributes,
    required String label,
    required Uint8List secret,
  }) => _transaction(() async {
    final Map<String, Uint8List> hashedAttributes = _hashAttributes(attributes);
    final DateTime now = DateTime.now();
    DateTime created = now;
    final List<_EncryptedItem> items = [];
    for (final _EncryptedItem item in _items) {
      if (_equalAttributes(item.hashedAttributes, hashedAttributes)) {
        created = _decrypt(item).created;
      } else {
        items.add(item);
      }
    }
    final FileKeyringItem item = FileKeyringItem(
      attributes: attributes,
      label: label,
      created: created,
      modified: now,
      secret: secret,
    );
    items.add(_EncryptedItem(hashedAttributes: hashedAttributes, data: _encrypt(item)));
    _items = items;
    _usageCount++;
    await _write();
  });

  /// Removes the items matching all the given [attributes].
  /// Returns whether an item has been removed.
  Future<bool> clear(Map<String, String> attributes) => _transaction(() async {
    final int count = _items.length;
    _items = _items.where((item) => !_matches(item, attributes)).toList();
    if (_items.length == count) {
      return false;
    }
    await _write();
    return true;
  });

  /// Writes the keyring to [file].
  Future<void> _write() async {
    final Uint8List variant = _fileType.encode([
      _salt.length,
      _salt,
      _iterations,
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      _usageCount,
      [for (final _EncryptedItem item in _items) item.toValue()],
    ]);
    final BytesBuilder builder = BytesBuilder(copy: false)
      ..add(_header)
      ..add([_majorVersion, _minorVersion])
      ..add(variant);
    final File temporary = File('${file.path}.${_random.nextInt(1 << 32).toRadixString(16)}.tmp');
    try {
      await temporary.create(exclusive: true);
      _makePrivate(temporary);
      await temporary.writeAsBytes(builder.takeBytes(), flush: true);
      await temporary.rename(file.path);
    } catch (_) {
      if (await temporary.exists()) {
        await temporary.delete();
      }
      rethrow;
    }
    _fileModified = await _lastModified();
  }

  /// Returns whether the [item] has all the given [attributes].
  bool _matches(_EncryptedItem item, Map<String, String> attributes) {
    for (final MapEntry<String, String> attribute in attributes.entries) {
      final Uint8List? mac = item.hashedAttributes[attribute.key];
      if (mac == null || mac.length != _macSize || !_constantTimeEquals(mac, _mac(_key, _utf8(attribute.value)))) {
        return false;
      }
    }
    return true;
  }

  /// Hashes the [attributes] values, so that items can be searched without being decrypted.
  Map<String, Uint8List> _hashAttributes(Map<String, String> attributes) => {
    for (final String name in attributes.keys.toList()..sort(_compareStrings)) name: _mac(_key, _utf8(attributes[name]!)),
  };

  /// Decrypts the given [item].
  FileKeyringItem _decrypt(_EncryptedItem item) {
    final Uint8List data = item.data;
    if (data.length < _blockSize + _macSize) {
      throw const FormatException('Invalid keyring item.');
    }
    final int macStart = data.length - _macSize;
    if (!_constantTimeEquals(Uint8List.sublistView(data, macStart), _mac(_key, Uint8List.sublistView(data, 0, macStart)))) {
      throw const FormatException('Invalid keyring item MAC.');
    }
    final int ivStart = macStart - _blockSize;
    final Uint8List padded = _cipher(
      encrypt: false,
      iv: Uint8List.sublistView(data, ivStart, macStart),
      data: Uint8List.sublistView(data, 0, ivStart),
    );
    final int padding = padded.isEmpty ? 0 : padded.last;
    if (padding == 0 || padding > _blockSize || padding > padded.length) {
      throw const FormatException('Invalid keyring item padding.');
    }
    final List<Object> values = _itemType.decode(Uint8List.sublistView(padded, 0, padded.length - padding)) as List<Object>;
    return FileKeyringItem(
      attributes: {
        for (final Object entry in values[0] as List<Object>) (entry as List<Object>)[0] as String: entry[1] as String,
      },
      label: values[1] as String,
      created: DateTime.fromMillisecondsSinceEpoch((values[2] as int) * 1000, isUtc: true),
      modified: DateTime.fromMillisecondsSinceEpoch((values[3] as int) * 1000, isUtc: true),
      secret: values[4] as Uint8List,
    );
  }

  /// Encrypts the given [item].
  Uint8List _encrypt(FileKeyringItem item) {
    final Uint8List serialized = _itemType.encode([
      [
        for (final String name in item.attributes.keys.toList()..sort(_compareStrings)) [name, item.attributes[name]!],
      ],
      item.label,
      item.created.millisecondsSinceEpoch ~/ 1000,
      item.modified.millisecondsSinceEpoch ~/ 1000,
      item.secret,
    ]);
    // PKCS #7 padding.
    final int padding = _blockSize - serialized.length % _blockSize;
    final Uint8List padded = Uint8List(serialized.length + padding)
      ..setAll(0, serialized)
      ..fillRange(serialized.length, serialized.length + padding, padding);
    final Uint8List iv = _randomBytes(_blockSize);
    final Uint8List encrypted = _cipher(encrypt: true, iv: iv, data: padded);
    final Uint8List data = Uint8List(encrypted.length + _blockSize + _macSize)
      ..setAll(0, encrypted)
      ..setAll(encrypted.length, iv);
    data.setAll(encrypted.length + _blockSize, _mac(_key, Uint8List.sublistView(data, 0, encrypted.length + _blockSize)));
    return data;
  }

  /// Encrypts or decrypts the [data] with AES-128-CBC, without padding.
  Uint8List _cipher({
    required bool encrypt,
    required Uint8List iv,
    required Uint8List data,
  }) {
    if (data.length % _blockSize != 0) {
      throw const FormatException('Invalid keyring item size.');
    }
    final AESInCBCMode cipher = AES.noPadding(_key).cbc(iv);
    return encrypt ? cipher.encrypt(data) : cipher.decrypt(data);
  }

  /// Returns [length] random bytes.
  Uint8List _randomBytes(int length) => Uint8List.fromList([for (int i = 0; i < length; i++) _random.nextInt(256)]);

  /// Derives the encryption key from the master [password].
  /// This is done in another isolate, as it takes some time.
  static Future<Uint8List> _deriveKey(Uint8List password, Uint8List salt, int iterations) => Isolate.run(() => pbkdf2(password, salt, iterations, _keySize).bytes);

  /// Computes the HMAC-SHA256 of the [data].
  static Uint8List _mac(Uint8List key, Uint8List data) => hmac_sha256.by(key).convert(data).bytes;
}

/// A decrypted keyring item.
class FileKeyringItem {
  /// The item attributes.
  final Map<String, String> attributes;

  /// The item label.
  final String label;

  /// The creation date.
  final DateTime created;

  /// The last modification date.
  final DateTime modified;

  /// The secret.
  final Uint8List secret;

  /// Creates a new file keyring item instance.
  const FileKeyringItem({
    required this.attributes,
    required this.label,
    required this.created,
    required this.modified,
    required this.secret,
  });
}

/// An encrypted keyring item.
class _EncryptedItem {
  /// The HMAC of each attribute value.
  final Map<String, Uint8List> hashedAttributes;

  /// The encrypted item, followed by the IV and the HMAC.
  final Uint8List data;

  /// Creates a new encrypted item instance.
  const _EncryptedItem({
    required this.hashedAttributes,
    required this.data,
  });

  /// Creates a new encrypted item instance from a GVariant value.
  factory _EncryptedItem.fromValue(List<Object> value) => _EncryptedItem(
    hashedAttributes: {
      for (final Object entry in value[0] as List<Object>) (entry as List<Object>)[0] as String: entry[1] as Uint8List,
    },
    data: value[1] as Uint8List,
  );

  /// Converts this item to a GVariant value.
  List<Object> toValue() => [
    [
      for (final String name in hashedAttributes.keys.toList()..sort(_compareStrings)) [name, hashedAttributes[name]!],
    ],
    data,
  ];
}

/// Compares two strings byte by byte, like `strcmp`.
int _compareStrings(String a, String b) {
  final Uint8List first = _utf8(a);
  final Uint8List second = _utf8(b);
  for (int i = 0; i < first.length && i < second.length; i++) {
    if (first[i] != second[i]) {
      return first[i] - second[i];
    }
  }
  return first.length - second.length;
}

/// Returns whether the two attribute maps are equal.
bool _equalAttributes(Map<String, Uint8List> first, Map<String, Uint8List> second) =>
    first.length == second.length && first.entries.every((entry) => second[entry.key] != null && _equals(entry.value, second[entry.key]!));

/// Returns whether the two lists are equal.
bool _equals(Uint8List first, Uint8List second) {
  if (first.length != second.length) {
    return false;
  }
  for (int i = 0; i < first.length; i++) {
    if (first[i] != second[i]) {
      return false;
    }
  }
  return true;
}

/// Returns whether the two lists are equal, in constant time.
bool _constantTimeEquals(Uint8List first, Uint8List second) {
  if (first.length != second.length) {
    return false;
  }
  int status = 0;
  for (int i = 0; i < first.length; i++) {
    status |= first[i] ^ second[i];
  }
  return status == 0;
}

/// Encodes the [value] to UTF-8.
Uint8List _utf8(String value) => Uint8List.fromList(utf8.encode(value));

/// An exclusive `flock` on a file.
class _FileLock {
  /// `O_RDWR | O_CREAT | O_CLOEXEC`.
  static const int _openFlags = 0x2 | 0x40 | 0x80000;

  /// `LOCK_EX | LOCK_NB`.
  static const int _lockExclusive = 2 | 4;

  /// `LOCK_UN`.
  static const int _unlock = 8;

  /// How long to wait for the lock.
  static const Duration _timeout = Duration(seconds: 10);

  /// The `open` function.
  static final int Function(Pointer<Utf8>, int, int) _open = DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Utf8>, Int32, Uint32), int Function(Pointer<Utf8>, int, int)>('open');

  /// The `flock` function.
  static final int Function(int, int) _flock = DynamicLibrary.process().lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('flock');

  /// The `close` function.
  static final int Function(int) _close = DynamicLibrary.process().lookupFunction<Int32 Function(Int32), int Function(int)>('close');

  /// The lock file descriptor.
  final int _fd;

  /// Creates a new file lock instance.
  const _FileLock._(this._fd);

  /// Acquires the lock on the file at the given [path], creating it if needed.
  /// The lock is polled, so that the isolate is never blocked by another process.
  static Future<_FileLock> acquire(String path) async {
    final Pointer<Utf8> nativePath = path.toNativeUtf8();
    final int fd;
    try {
      fd = _open(nativePath, _openFlags, 384 /* 0600 */);
    } finally {
      malloc.free(nativePath);
    }
    if (fd < 0) {
      throw FileSystemException('Cannot open the keyring lock file.', path);
    }
    final Stopwatch stopwatch = Stopwatch()..start();
    while (_flock(fd, _lockExclusive) != 0) {
      if (stopwatch.elapsed > _timeout) {
        _close(fd);
        throw FileSystemException('Cannot lock the keyring file.', path);
      }
      await Future.delayed(const Duration(milliseconds: 20));
    }
    return _FileLock._(fd);
  }

  /// Releases the lock.
  void release() {
    _flock(_fd, _unlock);
    _close(_fd);
  }
}

/// Restricts the [file] permissions to its owner, like libsecret does (`G_FILE_CREATE_PRIVATE`).
void _makePrivate(File file) {
  final int Function(Pointer<Utf8>, int) chmod = DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Utf8>, Uint32), int Function(Pointer<Utf8>, int)>('chmod');
  final Pointer<Utf8> path = file.path.toNativeUtf8();
  try {
    if (chmod(path, 384 /* 0600 */) != 0) {
      throw FileSystemException('Cannot restrict the keyring file permissions.', file.path);
    }
  } finally {
    malloc.free(path);
  }
}
