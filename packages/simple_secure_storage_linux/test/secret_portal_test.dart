import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_secure_storage_linux/src/secret_portal.dart';

/// The master secret returned by the fake portal.
final Uint8List _secret = Uint8List.fromList(List.generate(64, (i) => i));

/// A fake `org.freedesktop.portal.Secret` implementation.
class _FakePortal extends DBusObject {
  /// The advertised version.
  final int version;

  /// Creates a new fake portal instance.
  _FakePortal({required this.version}) : super(DBusObjectPath('/org/freedesktop/portal/desktop'));

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    if (interface == 'org.freedesktop.portal.Secret' && name == 'version') {
      return DBusGetPropertyResponse(DBusUint32(version));
    }
    return DBusMethodErrorResponse.unknownProperty();
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface != 'org.freedesktop.portal.Secret' || methodCall.name != 'RetrieveSecret') {
      return DBusMethodErrorResponse.unknownMethod();
    }
    final RandomAccessFile file = (methodCall.values[0] as DBusUnixFd).handle.toFile();
    final String token = methodCall.values[1].asStringVariantDict()['handle_token']!.asString();
    final String sender = methodCall.sender!.substring(1).replaceAll('.', '_');
    final DBusObjectPath requestPath = DBusObjectPath('/org/freedesktop/portal/desktop/request/$sender/$token');
    Future(() async {
      file.writeFromSync(_secret);
      file.closeSync();
      await client!.emitSignal(
        destination: methodCall.sender,
        path: requestPath,
        interface: 'org.freedesktop.portal.Request',
        name: 'Response',
        values: [const DBusUint32(0), DBusDict.stringVariant({})],
      );
    });
    return DBusMethodSuccessResponse([requestPath]);
  }
}

void main() {
  late Directory directory;
  late DBusServer server;
  late DBusAddress address;
  late DBusClient portalClient;

  Future<void> startPortal({required int version}) async {
    portalClient = DBusClient(address);
    await portalClient.requestName('org.freedesktop.portal.Desktop');
    await portalClient.registerObject(_FakePortal(version: version));
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('simple_secure_storage_linux_portal_test');
    server = DBusServer();
    address = await server.listenAddress(DBusAddress.unix(path: '${directory.path}/bus'));
  });

  tearDown(() async {
    await portalClient.close();
    await server.close();
    await directory.delete(recursive: true);
  });

  test('retrieves the secret from newer portal versions, as its first call', () async {
    await startPortal(version: 2);
    final DBusClient client = DBusClient(address);
    try {
      final SecretPortal portal = SecretPortal(client);
      expect(await portal.retrieveSecret(), _secret);
      expect(await portal.isAvailable(), isTrue);
    } finally {
      await client.close();
    }
  });

  test('is not available without the Secret interface', () async {
    await startPortal(version: 0);
    final DBusClient client = DBusClient(address);
    try {
      final SecretPortal portal = SecretPortal(client);
      expect(await portal.isAvailable(), isFalse);
      await expectLater(portal.retrieveSecret(), throwsA(isA<SecretPortalException>()));
    } finally {
      await client.close();
    }
  });
}
