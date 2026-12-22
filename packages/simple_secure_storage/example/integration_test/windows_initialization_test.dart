import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_secure_storage/simple_secure_storage.dart';
import 'package:test/test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Windows initialization', () {
    test('keeps the default namespace stable and separate from an explicit namespace', () async {
      final key = 'issue_23_${DateTime.now().microsecondsSinceEpoch}';
      await SimpleSecureStorage.initialize();
      addTearDown(() async {
        await SimpleSecureStorage.initialize();
        await SimpleSecureStorage.delete(key);
      });
      await SimpleSecureStorage.write(key, 'default');

      await SimpleSecureStorage.initialize(const InitializationOptions(namespace: 'eu.skyost.test'));
      expect(await SimpleSecureStorage.read(key), isNull);

      await SimpleSecureStorage.initialize();
      expect(await SimpleSecureStorage.read(key), 'default');
    });

    test('reports invalid channel arguments without crashing', () async {
      const channel = MethodChannel('fr.skyost.simple_secure_storage');
      final invalidArguments = throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'invalid_arguments'));

      await SimpleSecureStorage.initialize();
      await expectLater(channel.invokeMethod<void>('initialize', {'namespace': 42}), invalidArguments);
      for (final method in ['has', 'read', 'write', 'delete']) {
        await expectLater(channel.invokeMethod<void>(method, {}), invalidArguments);
      }
      await expectLater(channel.invokeMethod<void>('write', {'key': 'missing_value'}), invalidArguments);
    });
  }, skip: kIsWeb || defaultTargetPlatform != TargetPlatform.windows);
}
