import 'dart:io';
import 'dart:typed_data';

import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/core/widgets/accent.dart';
import 'package:fitness_tracker/core/widgets/plate_token.dart';
import 'package:fitness_tracker/data/models/milestone_token.dart';
import 'package:fitness_tracker/features/home/home_providers.dart';
import 'package:fitness_tracker/features/tokens/milestone_vault_screen.dart';
import 'package:fitness_tracker/services/token_export_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeTokenExportService implements TokenExportService {
  final Directory dir;
  bool openShareSheet;
  bool shouldThrow = false;
  final List<int> exportedMilestones = [];
  final List<int> sharedMilestones = [];

  _FakeTokenExportService(this.dir, {this.openShareSheet = false});

  @override
  Future<File> exportPng(
    EarnedMilestoneToken token, {
    String? athleteName,
    Brightness brightness = Brightness.dark,
  }) async {
    if (shouldThrow) throw StateError('Export failed');
    exportedMilestones.add(token.spec.milestoneCount);
    final file = File(
      p.join(dir.path, PlatformTokenExportService.fileNameFor(token)),
    );
    file.writeAsBytesSync(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]));
    return file;
  }

  @override
  Future<TokenShareResult> shareToken(
    EarnedMilestoneToken token, {
    String? athleteName,
    Brightness brightness = Brightness.dark,
  }) async {
    if (shouldThrow) throw StateError('Share failed');
    sharedMilestones.add(token.spec.milestoneCount);
    final file = await exportPng(
      token,
      athleteName: athleteName,
      brightness: brightness,
    );
    return TokenShareResult(
      file: file,
      pngBytes: file.readAsBytesSync(),
      openedShareSheet: openShareSheet,
    );
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vault_screen_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildVault({
    required MilestoneCollectionState state,
    required TokenExportService exportService,
    ThemeData? theme,
  }) {
    return ProviderScope(
      key: UniqueKey(),
      overrides: [
        milestoneCollectionProvider.overrideWith((ref) async => state),
        tokenExportServiceProvider.overrideWithValue(exportService),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        home: const MilestoneVaultScreen(),
      ),
    );
  }

  testWidgets('renders empty state with disabled Share latest token button', (
    tester,
  ) async {
    final exportService = _FakeTokenExportService(tempDir);
    const emptyState = MilestoneCollectionState(
      totalWorkouts: 0,
      earnedTokens: [],
      nextTarget: 1,
    );

    await tester.pumpWidget(
      buildVault(state: emptyState, exportService: exportService),
    );
    await tester.pumpAndSettle();

    expect(find.text('Milestone Vault'), findsOneWidget);
    expect(find.text('1 workout'), findsOneWidget);
    expect(find.text('0 earned'), findsOneWidget);
    expect(
      find.text('Complete your first workout to mint Collar Pin.'),
      findsOneWidget,
    );

    final shareBtn = tester.widget<AccentButton>(find.byType(AccentButton));
    expect(shareBtn.label, 'Share latest token');
    expect(shareBtn.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders earned tokens, unlock dates, and non-duplicated upcoming roadmap after partial clear', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final exportService = _FakeTokenExportService(tempDir);
    final earned = [
      EarnedMilestoneToken(
        spec: specForMilestone(1),
        unlockedAt: DateTime(2026, 10, 1),
        workoutCountAtUnlock: 1,
      ),
      EarnedMilestoneToken(
        spec: specForMilestone(5),
        unlockedAt: DateTime(2026, 10, 5),
        workoutCountAtUnlock: 5,
      ),
      EarnedMilestoneToken(
        spec: specForMilestone(10),
        unlockedAt: DateTime(2026, 10, 12),
        workoutCountAtUnlock: 10,
      ),
    ];
    // Simulate partial clear: totalWorkouts dropped to 2 while [1, 5, 10] stay earned.
    final state = MilestoneCollectionState(
      totalWorkouts: 2,
      earnedTokens: earned,
      nextTarget: 5,
    );

    await tester.pumpWidget(
      buildVault(state: state, exportService: exportService),
    );
    await tester.pumpAndSettle();

    expect(find.text('HIGHEST PLATE'), findsOneWidget);
    expect(find.text('3 earned'), findsOneWidget);
    expect(find.text('3 tokens minted'), findsOneWidget);
    expect(find.text('1 Oct'), findsOneWidget);
    expect(find.text('5 Oct'), findsOneWidget);
    expect(find.text('12 Oct'), findsOneWidget);

    // Collar Pin and Change Plate appear once (in Earned), never duplicated in Upcoming.
    expect(find.text('Collar Pin'), findsOneWidget);
    expect(find.text('Change Plate'), findsOneWidget);
    // Ten Plate appears in Hero ("Highest plate") + Earned card (2 total), not Upcoming.
    expect(find.text('Ten Plate'), findsNWidgets(2));

    // Upcoming starts at Quarter-Century (25).
    expect(find.text('Quarter-Century'), findsOneWidget);
    expect(find.text('23 workouts to go'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping earned token opens TokenDetailSheet with FilledButton, OutlinedButton, and SnackBar feedback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final exportService = _FakeTokenExportService(
      tempDir,
      openShareSheet: false,
    );
    final earned = [
      EarnedMilestoneToken(
        spec: specForMilestone(1),
        unlockedAt: DateTime(2026, 10, 1),
        workoutCountAtUnlock: 1,
      ),
      EarnedMilestoneToken(
        spec: specForMilestone(5),
        unlockedAt: DateTime(2026, 10, 5),
        workoutCountAtUnlock: 5,
      ),
    ];
    final state = MilestoneCollectionState(
      totalWorkouts: 6,
      earnedTokens: earned,
      nextTarget: 10,
    );

    await tester.pumpWidget(
      buildVault(
        state: state,
        exportService: exportService,
        theme: AppTheme.darkTheme,
      ),
    );
    await tester.pumpAndSettle();

    // Tap the Change Plate earned card.
    await tester.tap(find.text('5 workouts'));
    await tester.pumpAndSettle();

    expect(find.byType(TokenDetailSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TokenDetailSheet),
        matching: find.byType(AccentButton),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.text('Share card'),
        matching: find.byType(FilledButton),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Save PNG'),
        matching: find.byType(OutlinedButton),
      ),
      findsOneWidget,
    );
    expect(find.text('plate_5'), findsOneWidget);
    expect(find.text('2026-10-05'), findsOneWidget);

    // Tap Save PNG -> invokes exportPng and shows SnackBar.
    await tester.tap(find.text('Save PNG'));
    await tester.pumpAndSettle();
    expect(exportService.exportedMilestones, contains(5));
    expect(
      find.text('Saved token card to foundry_token_5_workouts.png'),
      findsOneWidget,
    );

    // Clear SnackBar, then tap Share card (fallback when share sheet unavailable).
    ScaffoldMessenger.of(
      tester.element(find.byType(MilestoneVaultScreen)),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Share card'));
    await tester.pumpAndSettle();
    expect(exportService.sharedMilestones, contains(5));
    expect(
      find.textContaining('Share sheet unavailable — saved PNG to'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('PlateTokenGraphic and PlateTokenPill render across tiers in light and dark themes', (
    tester,
  ) async {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PlateTokenGraphic(spec: specForMilestone(1), size: 32),
                PlateTokenGraphic(
                  spec: specForMilestone(50),
                  size: 56,
                  useChampagneAccent: true,
                ),
                PlateTokenGraphic(spec: specForMilestone(100), size: 72),
                PlateTokenGraphic(
                  spec: specForMilestone(150),
                  size: 72,
                  unlocked: false,
                ),
                PlateTokenPill(spec: specForMilestone(25)),
                PlateTokenPill(
                  spec: specForMilestone(100),
                  useChampagneAccent: true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PlateTokenGraphic), findsNWidgets(6));
      expect(find.byType(PlateTokenPill), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('renders error state with Retry and fits 320px and 360px viewports with 1000+ plate', (
    tester,
  ) async {
    final exportService = _FakeTokenExportService(tempDir);

    // 1. Provider error state renders retry card cleanly.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          milestoneCollectionProvider.overrideWith(
            (ref) async => throw StateError('Simulated DB failure'),
          ),
          tokenExportServiceProvider.overrideWithValue(exportService),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const MilestoneVaultScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load milestone vault'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Narrow 320px and 360px viewports with 1000-workout Master Plate + TokenDetailSheet.
    final earned = [
      for (final m in [1, 5, 10, 25, 50, 75, 100, 1000])
        EarnedMilestoneToken(
          spec: specForMilestone(m),
          unlockedAt: DateTime(2026, 11, 1),
          workoutCountAtUnlock: m,
        ),
    ];
    final state1000 = MilestoneCollectionState(
      totalWorkouts: 1000,
      earnedTokens: earned,
      nextTarget: 1050,
    );

    for (final width in [320.0, 360.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildVault(state: state1000, exportService: exportService),
      );
      await tester.pumpAndSettle();

      expect(find.text('Master Plate · 1000'), findsAtLeast(1));
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('1000 workouts'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('1000 workouts'));
      await tester.pumpAndSettle();

      expect(find.byType(TokenDetailSheet), findsOneWidget);
      expect(find.text('Share card'), findsOneWidget);
      expect(find.text('Save PNG'), findsOneWidget);
      expect(tester.takeException(), isNull);

      Navigator.of(tester.element(find.byType(TokenDetailSheet))).pop();
      await tester.pumpAndSettle();
    }
  });
}
