import 'dart:io';

import 'package:fitness_tracker/data/models/milestone_token.dart';
import 'package:fitness_tracker/services/token_card_renderer.dart';
import 'package:fitness_tracker/services/token_export_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pngMagic = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  const shareChannel = MethodChannel('com.fourandhalf.fitness_tracker/share');

  final sampleToken = EarnedMilestoneToken(
    spec: specForMilestone(100),
    unlockedAt: DateTime(2026, 11, 15, 9, 30),
    workoutCountAtUnlock: 100,
    triggerSessionId: 42,
  );

  group('TokenCardRenderer', () {
    const renderer = TokenCardRenderer();

    for (final brightness in [Brightness.dark, Brightness.light]) {
      test('renders valid 1080x1350 PNG in ${brightness.name} mode', () async {
        final bytes = await renderer.renderPng(
          sampleToken,
          athleteName: 'Alex',
          brightness: brightness,
        );

        expect(bytes, isNotEmpty);
        expect(bytes.sublist(0, 8), pngMagic);

        final decoded = img.decodePng(bytes);
        expect(decoded, isNotNull);
        expect(decoded!.width, 1080);
        expect(decoded.height, 1350);
      });
    }

    test('renders Master Plate with default athlete name and validates dimensions', () async {
      final masterToken = EarnedMilestoneToken(
        spec: specForMilestone(150),
        unlockedAt: DateTime(2026, 12, 1),
        workoutCountAtUnlock: 150,
      );
      final bytes = await renderer.renderPng(masterToken);
      expect(bytes.sublist(0, 8), pngMagic);
      final decoded = img.decodePng(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 1080);
      expect(decoded.height, 1350);

      await expectLater(
        () => renderer.renderPng(masterToken, width: 0, height: 100),
        throwsArgumentError,
      );
    });

    test('renders cleanly for 4-digit 1000 milestone, empty athleteName, and very long athleteName', () async {
      final token1000 = EarnedMilestoneToken(
        spec: specForMilestone(1000),
        unlockedAt: DateTime(2026, 12, 3),
        workoutCountAtUnlock: 1000,
      );

      final emptyNameBytes = await renderer.renderPng(
        token1000,
        athleteName: '   ',
        brightness: Brightness.light,
      );
      expect(emptyNameBytes.sublist(0, 8), pngMagic);
      final emptyDecoded = img.decodePng(emptyNameBytes);
      expect(emptyDecoded, isNotNull);
      expect(emptyDecoded!.width, 1080);
      expect(emptyDecoded.height, 1350);

      final longNameBytes = await renderer.renderPng(
        token1000,
        athleteName: 'AlexandriaConstantinopolitano_${'X' * 100}',
        brightness: Brightness.dark,
      );
      expect(longNameBytes.sublist(0, 8), pngMagic);
      final longDecoded = img.decodePng(longNameBytes);
      expect(longDecoded, isNotNull);
      expect(longDecoded!.width, 1080);
      expect(longDecoded.height, 1350);
    });
  });

  group('PlatformTokenExportService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('token_export_test_');
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, null);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('exportPng writes foundry_token_<N>_workouts.png with valid PNG bytes', () async {
      final service = PlatformTokenExportService(
        directoryProvider: () async => tempDir,
      );

      final file = await service.exportPng(
        sampleToken,
        athleteName: 'Sam',
        brightness: Brightness.light,
      );

      expect(p.basename(file.path), 'foundry_token_100_workouts.png');
      expect(await file.exists(), isTrue);

      final bytes = await file.readAsBytes();
      expect(bytes.sublist(0, 8), pngMagic);
      final decoded = img.decodePng(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 1080);
      expect(decoded.height, 1350);
    });

    test('shareToken returns openedShareSheet == true when platformSharer succeeds', () async {
      File? sharedFile;
      String? sharedTitle;
      String? sharedText;

      final service = PlatformTokenExportService(
        directoryProvider: () async => tempDir,
        platformSharer: (file, title, text) async {
          sharedFile = file;
          sharedTitle = title;
          sharedText = text;
          return true;
        },
      );

      final result = await service.shareToken(
        sampleToken,
        athleteName: 'Alex',
        brightness: Brightness.dark,
      );

      expect(result.openedShareSheet, isTrue);
      expect(result.file.existsSync(), isTrue);
      expect(p.basename(result.file.path), 'foundry_token_100_workouts.png');
      expect(result.pngBytes.sublist(0, 8), pngMagic);
      expect(sharedFile?.path, result.file.path);
      expect(sharedTitle, 'Centurion Plate');
      expect(sharedText, 'Centurion Plate · 100 workouts logged');
    });

    test('shareToken invokes MethodChannel and returns openedShareSheet == true when channel returns true', () async {
      MethodCall? capturedCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, (call) async {
        capturedCall = call;
        return true;
      });

      final service = PlatformTokenExportService(
        directoryProvider: () async => tempDir,
      );

      final token1 = EarnedMilestoneToken(
        spec: specForMilestone(1),
        unlockedAt: DateTime(2026, 10, 1),
        workoutCountAtUnlock: 1,
      );
      final result = await service.shareToken(token1);

      expect(result.openedShareSheet, isTrue);
      expect(capturedCall?.method, 'shareImage');
      final args = Map<String, dynamic>.from(capturedCall!.arguments as Map);
      expect(args['path'], result.file.path);
      expect(args['title'], 'Collar Pin');
      expect(args['text'], 'Collar Pin · 1 workout logged');
    });

    test('shareToken falls back to openedShareSheet == false with valid persisted File on MissingPluginException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, (call) async {
        throw MissingPluginException('No share channel');
      });

      final service = PlatformTokenExportService(
        directoryProvider: () async => tempDir,
      );

      final result = await service.shareToken(sampleToken);

      expect(result.openedShareSheet, isFalse);
      expect(await result.file.exists(), isTrue);
      expect(p.basename(result.file.path), 'foundry_token_100_workouts.png');
      final diskBytes = await result.file.readAsBytes();
      expect(diskBytes.sublist(0, 8), pngMagic);
      final decoded = img.decodePng(diskBytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 1080);
      expect(decoded.height, 1350);
    });
  });
}
