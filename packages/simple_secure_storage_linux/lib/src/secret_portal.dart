import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';

/// Retrieves the master secret of a sandboxed application from the
/// [Secret portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Secret.html).
///
/// This mimics what libsecret does in `secret-file-backend.c`, so that the same secret is returned.
class SecretPortal {
  /// The portal bus name.
  static const String _busName = 'org.freedesktop.portal.Desktop';

  /// The portal object path.
  static final DBusObjectPath _objectPath = DBusObjectPath('/org/freedesktop/portal/desktop');

  /// The Secret portal interface.
  static const String _interface = 'org.freedesktop.portal.Secret';

  /// The portal version supported by libsecret.
  static const int _version = 1;

  /// The size of the master secret expected by libsecret.
  static const int _secretSize = 64;

  /// The session bus client.
  final DBusClient _client;

  /// Creates a new Secret portal instance.
  SecretPortal(this._client);

  /// Returns whether the portal is available with the version supported by libsecret.
  Future<bool> isAvailable() async {
    try {
      final DBusValue version = await DBusRemoteObject(_client, name: _busName, path: _objectPath).getProperty(_interface, 'version', signature: DBusSignature('u'));
      return version.asUint32() == _version;
    } on DBusMethodResponseException {
      return false;
    }
  }

  /// Retrieves the master secret.
  Future<Uint8List> retrieveSecret() async {
    // Make sure that we know our unique name, which is part of the request path.
    await _client.ping();
    final String token = 'simple_secure_storage${Random.secure().nextInt(1 << 31)}';
    final String sender = _client.uniqueName.substring(1).replaceAll('.', '_');
    final DBusObjectPath requestPath = DBusObjectPath('/org/freedesktop/portal/desktop/request/$sender/$token');

    final Completer<int> response = Completer();
    // Subscribing before calling the method ensures that the match rule is registered first.
    final StreamSubscription<DBusSignal> subscription =
        DBusSignalStream(
          _client,
          interface: 'org.freedesktop.portal.Request',
          name: 'Response',
          path: requestPath,
          signature: DBusSignature('ua{sv}'),
        ).listen(
          (signal) {
            if (!response.isCompleted) {
              response.complete(signal.values[0].asUint32());
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!response.isCompleted) {
              response.completeError(error, stackTrace);
            }
          },
        );

    final Pipe pipe = await Pipe.create();
    final Future<Uint8List> secret = _readSecret(pipe.read);
    try {
      try {
        await _client.callMethod(
          destination: _busName,
          path: _objectPath,
          interface: _interface,
          name: 'RetrieveSecret',
          values: [
            DBusUnixFd(ResourceHandle.fromWritePipe(pipe.write)),
            DBusDict.stringVariant({'handle_token': DBusString(token)}),
          ],
          replySignature: DBusSignature('o'),
        );
      } finally {
        // The portal has its own copy of the file descriptor. Closing ours allows to detect the end of the secret.
        await pipe.write.close();
      }
      final int result = await response.future;
      if (result != 0) {
        throw SecretPortalException('The Secret portal refused to provide the master secret (response $result).');
      }
      final Uint8List value = await secret;
      if (value.length != _secretSize) {
        throw const SecretPortalException('The Secret portal returned an invalid master secret.');
      }
      return value;
    } finally {
      await subscription.cancel();
      unawaited(secret.then((_) {}, onError: (_) {}));
    }
  }

  /// Reads the secret written by the portal to the [pipe].
  static Future<Uint8List> _readSecret(Stream<List<int>> pipe) async {
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in pipe) {
      builder.add(chunk);
      // Like libsecret, only read the expected size.
      if (builder.length >= _secretSize) {
        break;
      }
    }
    final Uint8List bytes = builder.takeBytes();
    return bytes.length > _secretSize ? Uint8List.sublistView(bytes, 0, _secretSize) : bytes;
  }
}

/// Thrown when the Secret portal cannot provide the master secret.
class SecretPortalException implements Exception {
  /// The error message.
  final String message;

  /// Creates a new Secret portal exception instance.
  const SecretPortalException(this.message);

  @override
  String toString() => 'SecretPortalException: $message';
}
