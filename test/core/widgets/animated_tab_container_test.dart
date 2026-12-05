import 'package:fitness_tracker/core/widgets/animated_tab_container.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StatefulCounterTab extends StatefulWidget {
  final String label;

  const _StatefulCounterTab({required this.label});

  @override
  State<_StatefulCounterTab> createState() => _StatefulCounterTabState();
}

class _StatefulCounterTabState extends State<_StatefulCounterTab> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: () => setState(() => _count++),
        child: Text('${widget.label}: $_count'),
      ),
    );
  }
}

void main() {
  Widget buildHarness({
    required int currentIndex,
    required List<Widget> children,
    bool disableAnimations = false,
    Duration duration = const Duration(milliseconds: 220),
    double slideOffset = 0.035,
  }) {
    return MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Material(
          child: SizedBox(
            width: 400,
            height: 600,
            child: AnimatedTabContainer(
              currentIndex: currentIndex,
              duration: duration,
              slideOffset: slideOffset,
              children: children,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('only active child is onstage and ticker-enabled initially', (
    tester,
  ) async {
    const children = [
      Center(child: Text('Tab 0')),
      Center(child: Text('Tab 1')),
      Center(child: Text('Tab 2')),
    ];

    await tester.pumpWidget(buildHarness(currentIndex: 0, children: children));

    expect(find.text('Tab 0'), findsOneWidget);
    expect(find.text('Tab 1'), findsNothing);
    expect(find.text('Tab 2'), findsNothing);
    // Inactive tabs stay mounted offstage so their state is preserved.
    expect(find.text('Tab 1', skipOffstage: false), findsOneWidget);
    expect(find.text('Tab 2', skipOffstage: false), findsOneWidget);

    final tickerModes = tester
        .widgetList<TickerMode>(find.byType(TickerMode, skipOffstage: false))
        .toList();
    expect(tickerModes.map((m) => m.enabled).toList(), [true, false, false]);
  });

  testWidgets(
    'forward switch animates directional slide and cross-fade then settles',
    (tester) async {
      const children = [
        Center(child: Text('Tab 0')),
        Center(child: Text('Tab 1')),
        Center(child: Text('Tab 2')),
      ];

      await tester.pumpWidget(
        buildHarness(currentIndex: 0, children: children),
      );
      await tester.pumpWidget(
        buildHarness(currentIndex: 2, children: children),
      );

      // Mid-animation: Tab 0 (outgoing) and Tab 2 (incoming) are onstage; Tab 1 stays offstage.
      await tester.pump(const Duration(milliseconds: 110));
      expect(find.text('Tab 0'), findsOneWidget);
      expect(find.text('Tab 1'), findsNothing);
      expect(find.text('Tab 2'), findsOneWidget);

      final tab0Slide = tester.widget<SlideTransition>(
        find.ancestor(
          of: find.text('Tab 0'),
          matching: find.byType(SlideTransition),
        ),
      );
      final tab2Slide = tester.widget<SlideTransition>(
        find.ancestor(
          of: find.text('Tab 2'),
          matching: find.byType(SlideTransition),
        ),
      );
      final tab0Fade = tester.widget<FadeTransition>(
        find.ancestor(
          of: find.text('Tab 0'),
          matching: find.byType(FadeTransition),
        ),
      );
      final tab2Fade = tester.widget<FadeTransition>(
        find.ancestor(
          of: find.text('Tab 2'),
          matching: find.byType(FadeTransition),
        ),
      );

      // Moving right: outgoing shifts left (dx < 0), incoming enters from right (dx > 0).
      expect(tab0Slide.position.value.dx, lessThan(0));
      expect(tab2Slide.position.value.dx, greaterThan(0));
      expect(tab0Fade.opacity.value, inExclusiveRange(0.0, 1.0));
      expect(tab2Fade.opacity.value, inExclusiveRange(0.0, 1.0));

      // Settle: only Tab 2 remains onstage at rest.
      await tester.pumpAndSettle();
      expect(find.text('Tab 0'), findsNothing);
      expect(find.text('Tab 1'), findsNothing);
      expect(find.text('Tab 2'), findsOneWidget);
    },
  );

  testWidgets('backward switch slides in the opposite direction', (
    tester,
  ) async {
    const children = [
      Center(child: Text('Tab 0')),
      Center(child: Text('Tab 1')),
      Center(child: Text('Tab 2')),
    ];

    await tester.pumpWidget(buildHarness(currentIndex: 2, children: children));
    await tester.pumpWidget(buildHarness(currentIndex: 0, children: children));
    await tester.pump(const Duration(milliseconds: 110));

    final tab2Slide = tester.widget<SlideTransition>(
      find.ancestor(
        of: find.text('Tab 2'),
        matching: find.byType(SlideTransition),
      ),
    );
    final tab0Slide = tester.widget<SlideTransition>(
      find.ancestor(
        of: find.text('Tab 0'),
        matching: find.byType(SlideTransition),
      ),
    );

    // Moving left: outgoing shifts right (dx > 0), incoming enters from left (dx < 0).
    expect(tab2Slide.position.value.dx, greaterThan(0));
    expect(tab0Slide.position.value.dx, lessThan(0));

    await tester.pumpAndSettle();
    expect(find.text('Tab 0'), findsOneWidget);
    expect(find.text('Tab 2'), findsNothing);
  });

  testWidgets('preserves child state across tab switches', (tester) async {
    const children = [
      _StatefulCounterTab(label: 'First'),
      _StatefulCounterTab(label: 'Second'),
    ];

    await tester.pumpWidget(buildHarness(currentIndex: 0, children: children));
    await tester.tap(find.text('First: 0'));
    await tester.pump();
    expect(find.text('First: 1'), findsOneWidget);

    await tester.pumpWidget(buildHarness(currentIndex: 1, children: children));
    await tester.pumpAndSettle();
    expect(find.text('Second: 0'), findsOneWidget);

    await tester.pumpWidget(buildHarness(currentIndex: 0, children: children));
    await tester.pumpAndSettle();
    expect(find.text('First: 1'), findsOneWidget);
  });

  testWidgets('handles rapid mid-flight tab switches cleanly', (tester) async {
    const children = [
      Center(child: Text('Tab 0')),
      Center(child: Text('Tab 1')),
      Center(child: Text('Tab 2')),
    ];

    await tester.pumpWidget(buildHarness(currentIndex: 0, children: children));
    await tester.pumpWidget(buildHarness(currentIndex: 1, children: children));
    await tester.pump(const Duration(milliseconds: 60));

    // Interrupt mid-flight and jump to Tab 2.
    await tester.pumpWidget(buildHarness(currentIndex: 2, children: children));
    await tester.pump(const Duration(milliseconds: 60));

    // Tab 0 is immediately offstage; Tab 1 -> Tab 2 is animating.
    expect(find.text('Tab 0'), findsNothing);
    expect(find.text('Tab 1'), findsOneWidget);
    expect(find.text('Tab 2'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Tab 0'), findsNothing);
    expect(find.text('Tab 1'), findsNothing);
    expect(find.text('Tab 2'), findsOneWidget);
  });

  testWidgets('snaps immediately when disableAnimations is true', (
    tester,
  ) async {
    const children = [
      Center(child: Text('Tab 0')),
      Center(child: Text('Tab 1')),
    ];

    await tester.pumpWidget(
      buildHarness(
        currentIndex: 0,
        children: children,
        disableAnimations: true,
      ),
    );
    await tester.pumpWidget(
      buildHarness(
        currentIndex: 1,
        children: children,
        disableAnimations: true,
      ),
    );

    // No extra frames needed: Tab 0 is immediately offstage and Tab 1 is visible.
    expect(find.text('Tab 0'), findsNothing);
    expect(find.text('Tab 1'), findsOneWidget);
  });

  testWidgets('outgoing tab ignores pointer events during transition', (
    tester,
  ) async {
    var tab0Taps = 0;
    var tab1Taps = 0;

    final children = [
      Center(
        child: GestureDetector(
          onTap: () => tab0Taps++,
          child: const SizedBox(width: 200, height: 200, child: Text('Tap 0')),
        ),
      ),
      Center(
        child: GestureDetector(
          onTap: () => tab1Taps++,
          child: const SizedBox(width: 200, height: 200, child: Text('Tap 1')),
        ),
      ),
    ];

    await tester.pumpWidget(buildHarness(currentIndex: 0, children: children));
    await tester.pumpWidget(buildHarness(currentIndex: 1, children: children));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Tap 1'));
    expect(tab0Taps, 0);
    expect(tab1Taps, 1);

    await tester.pumpAndSettle();
  });
}
