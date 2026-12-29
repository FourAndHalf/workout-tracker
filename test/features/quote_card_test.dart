import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/features/home/home_providers.dart';
import 'package:fitness_tracker/features/home/quote_icons.dart';
import 'package:fitness_tracker/features/home/widgets/quote_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

Widget _host(QuoteCard card, {double textScale = 1, ThemeData? theme}) =>
    MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: SingleChildScrollView(child: card)),
      ),
    );

void main() {
  const short = MotivationQuote(quote: 'Keep going.', source: 'Someone');

  testWidgets('shows the quote, its author and the dotted icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(QuoteCard(quote: short, icon: quoteIcons.first)),
    );
    expect(find.text('Keep going.'), findsOneWidget);
    expect(find.text('Someone'), findsOneWidget);
    expect(
      tester.widget<DotIcon>(find.byType(DotIcon)).icon,
      same(quoteIcons.first),
    );
    expect(find.byIcon(LucideIcons600.quote), findsNothing);
  });

  testWidgets('hanging icons touch the top edge, others sit below it', (
    tester,
  ) async {
    Future<double> gap(QuoteIcon icon) async {
      await tester.pumpWidget(_host(QuoteCard(quote: short, icon: icon)));
      return tester.getTopLeft(find.byType(DotIcon)).dy -
          tester.getTopLeft(find.byType(QuoteCard)).dy;
    }

    expect(
      await gap(quoteIcons.firstWhere((i) => i.hanging)),
      lessThanOrEqualTo(1),
    );
    expect(await gap(quoteIcons.firstWhere((i) => !i.hanging)), greaterThan(8));
  });

  testWidgets('a long quote in large text grows the card, clear of any icon', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const text =
        'People do not decide their futures, they decide their habits and '
        'their habits decide their futures.';
    for (final icon in quoteIcons) {
      await tester.pumpWidget(
        _host(
          QuoteCard(
            quote: const MotivationQuote(quote: text, source: 'F.M. Alexander'),
            icon: icon,
          ),
          textScale: 2,
          theme: AppTheme.darkTheme,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester
            .getRect(find.text(text))
            .overlaps(tester.getRect(find.byType(DotIcon))),
        isFalse,
        reason: icon.name,
      );
    }
  });
}
