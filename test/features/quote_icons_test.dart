import 'package:fitness_tracker/features/home/quote_icons.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('has 20 distinct, well-formed icons', () {
    expect(quoteIcons, hasLength(20));
    expect(quoteIcons.map((i) => i.name).toSet(), hasLength(20));
    expect(quoteIcons.map((i) => i.encoded).toSet(), hasLength(20));
    for (final icon in quoteIcons) {
      expect(icon.rows.length, inInclusiveRange(5, 16), reason: icon.name);
      expect(icon.rows.first.length, lessThanOrEqualTo(15));
      for (final row in icon.rows) {
        expect(row.length, icon.rows.first.length, reason: icon.name);
        expect(row, matches(RegExp(r'^[.#]+$')), reason: icon.name);
      }
    }
  });

  test('encodes rows with slashes and marks hanging icons', () {
    const plain = QuoteIcon('a', ['#.', '.#']);
    const hanging = QuoteIcon('b', ['#.', '.#'], hanging: true);
    expect(plain.encoded, '#./.#');
    expect(hanging.encoded, '^#./.#');
  });

  test('keeps one icon for the whole calendar day', () {
    expect(
      dailyQuoteIcon(DateTime(2026, 12, 29)),
      same(dailyQuoteIcon(DateTime(2026, 12, 29, 23, 59))),
    );
  });

  test('shows all 20 before repeating, in a new order each cycle', () {
    List<String> cycle(int n) => [
      for (var d = 0; d < 20; d++)
        dailyQuoteIcon(DateTime(2024, 1, 1 + n * 20 + d)).name,
    ];
    for (var n = -3; n < 60; n++) {
      expect(cycle(n).toSet(), hasLength(20), reason: 'cycle $n');
      expect(cycle(n), isNot(cycle(n + 1)), reason: 'cycle $n');
    }
  });

  test('never shows the same icon two days running', () {
    for (var d = -400; d < 3650; d++) {
      expect(
        dailyQuoteIcon(DateTime(2024, 1, 1 + d)),
        isNot(same(dailyQuoteIcon(DateTime(2024, 1, 2 + d)))),
        reason: 'day $d',
      );
    }
  });
}
