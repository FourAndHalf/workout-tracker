import 'package:fitness_tracker/core/theme/app_colors.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/core/widgets/accent.dart';
import 'package:fitness_tracker/core/widgets/press_scale.dart';
import 'package:fitness_tracker/core/widgets/sliding_segmented_control.dart';
import 'package:fitness_tracker/core/widgets/splash_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('PressScale scales on pointer down, resets on up, and fires onTap', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Center(
            child: PressScale(
              onTap: () => tapped++,
              child: const SizedBox(width: 80, height: 44, child: Text('Tap')),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Tap')),
    );
    await tester.pump();
    final downScale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(downScale.scale, lessThan(1.0));

    await gesture.up();
    await tester.pumpAndSettle();
    final upScale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(upScale.scale, 1.0);
    expect(tapped, 1);
  });

  testWidgets('PressScale and SplashReveal respect reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: SplashReveal(
            child: Scaffold(
              body: Center(
                child: AccentChip(
                  label: 'Push',
                  selected: false,
                  onTap: () {},
                  dense: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // SplashReveal should complete immediately under reduced motion.
    expect(find.text('Push'), findsOneWidget);
    // AccentChip dense still meets the 44px minimum touch target height.
    final chipBox = tester.getSize(find.byType(AccentChip));
    expect(chipBox.height, greaterThanOrEqualTo(44));
  });

  testWidgets('SlidingSegmentedControl uses composited FractionalTranslation', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SlidingSegmentedControl(
            labels: const ['Prebuilt', 'Community'],
            position: 0.5,
            onSelected: (i) => selected = i,
          ),
        ),
      ),
    );

    final translation = tester.widget<FractionalTranslation>(
      find.descendant(
        of: find.byType(SlidingSegmentedControl),
        matching: find.byType(FractionalTranslation),
      ),
    );
    expect(translation.translation, const Offset(0.5, 0));

    await tester.tap(find.text('Community'));
    await tester.pump();
    expect(selected, 1);
  });

  test('AppTheme.systemOverlayStyle matches light and dark brightness', () {
    final light = AppTheme.systemOverlayStyle(Brightness.light, AppColors.light);
    expect(light.statusBarIconBrightness, Brightness.dark);
    expect(light.systemNavigationBarColor, AppColors.light.background);
    expect(light.systemNavigationBarIconBrightness, Brightness.dark);

    final dark = AppTheme.systemOverlayStyle(Brightness.dark, AppColors.dark);
    expect(dark.statusBarIconBrightness, Brightness.light);
    expect(dark.systemNavigationBarColor, AppColors.dark.background);
    expect(dark.systemNavigationBarIconBrightness, Brightness.light);
  });
}
