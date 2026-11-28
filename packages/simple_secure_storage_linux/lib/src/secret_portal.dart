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

  /// The first portal version providing `RetrieveSecret`. Later versions keep this method.
  static const int _minimumVersion = 1;

  /// The size of the master secret expected by libsecret.
  static const int _secretSize = 64;

  /// How long to wait for the master secret, once the portal has answered.
  static const Duration _timeout = Duration(seconds: 10);

  /// The session bus client.
  final DBusClient _client;

  /// Creates a new Secret portal instance.
  SecretPortal(this._client);

  /// Returns whether the portal is available with a version providing `RetrieveSecret`.
  Future<bool> isAvailable() async {
    try {
      final DBusValue version = await DBusRemoteObject(_client, name: _busName, path: _objectPath).getProperty(_interface, 'version', signature: DBusSignature('u'));
      return version.asUint32() >= _minimumVersion;
    } on DBusMethodResponseException {
      return false;
    }
  }

  /// Retrieves the master secret.
  Future<Uint8List> retrieveSecret() async {
    // Querying the portal connects the client, so that its unique name (part of the request path) is known.
    // A ping cannot be used instead, as the Flatpak D-Bus proxy denies it.
    if (!await isAvailable()) {
      throw const SecretPortalException('The Secret portal is not available.');
    }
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
      final Uint8List value = await secret.timeout(
        _timeout,
        onTimeout: () => throw const SecretPortalException('The Secret portal did not provide the master secret.'),
      );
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
  ///
  /// Like libsecret, only the expected size is read. Then, the pipe is not awaited anymore : cancelling its
  /// subscription may only complete once every copy of its write end has been closed.
  static Future<Uint8List> _readSecret(Stream<List<int>> pipe) {
    final Completer<Uint8List> completer = Completer();
    final BytesBuilder builder = BytesBuilder(copy: false);
    void complete() {
      if (!completer.isCompleted) {
        final Uint8List bytes = builder.takeBytes();
        completer.complete(bytes.length > _secretSize ? Uint8List.sublistView(bytes, 0, _secretSize) : bytes);
      }
    }

    late final StreamSubscription<List<int>> subscription;
    subscription = pipe.listen(
      (chunk) {
        builder.add(chunk);
        if (builder.length >= _secretSize) {
          complete();
          unawaited(subscription.cancel());
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: complete,
      cancelOnError: true,
    );
    return completer.future;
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
