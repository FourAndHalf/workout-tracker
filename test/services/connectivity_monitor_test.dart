import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FakeConnectivityMonitor', () {
    test('reports initial state and emits deduplicated transitions', () async {
      final monitor = FakeConnectivityMonitor(initialOnline: false);
      expect(await monitor.isOnline, isFalse);

      final events = <bool>[];
      final sub = monitor.onConnectivityChanged.listen(events.add);

      monitor.setOnline(false); // unchanged, should not emit
      monitor.setOnline(true);
      monitor.setOnline(true); // unchanged, should not emit
      monitor.setOnline(false);
      await Future<void>.delayed(Duration.zero);

      expect(await monitor.isOnline, isFalse);
      expect(events, [true, false]);

      await sub.cancel();
      monitor.dispose();

      // Calling setOnline after dispose is a safe no-op.
      monitor.setOnline(true);
    });
  });

  group('PlatformConnectivityMonitor', () {
    test('falls back safely when platform channels are unmocked', () async {
      final monitor = PlatformConnectivityMonitor();

      expect(await monitor.isOnline, isTrue);

      final events = <bool>[];
      final sub = monitor.onConnectivityChanged.listen(events.add);
      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);

      await sub.cancel();
      monitor.dispose();
      expect(await monitor.isOnline, isFalse);
    });

    test('reads mocked MethodChannel and deduplicates EventChannel updates', () async {
      const methodChannel = MethodChannel(
        'com.fourandhalf.fitness_tracker/connectivity/methods',
      );
      const eventChannelName =
          'com.fourandhalf.fitness_tracker/connectivity/events';
      const codec = StandardMethodCodec();

      var nativeOnline = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            if (call.method == 'getIsOnline') return nativeOnline;
            return null;
          });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler(eventChannelName, (message) async {
            final call = codec.decodeMethodCall(message);
            if (call.method == 'listen' || call.method == 'cancel') {
              return codec.encodeSuccessEnvelope(null);
            }
            return null;
          });

      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler(eventChannelName, null);
      });

      final monitor = PlatformConnectivityMonitor();
      expect(await monitor.isOnline, isFalse);
      nativeOnline = true;
      expect(await monitor.isOnline, isTrue);

      final events = <bool>[];
      final sub = monitor.onConnectivityChanged.listen(events.add);

      Future<void> emitNative(bool value) async {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              eventChannelName,
              codec.encodeSuccessEnvelope(value),
              (_) {},
            );
      }

      await emitNative(false);
      await emitNative(false);
      await emitNative(true);
      await emitNative(true);
      await emitNative(false);
      await Future<void>.delayed(Duration.zero);

      expect(events, [false, true, false]);

      await sub.cancel();
      monitor.dispose();
    });
  });
}
