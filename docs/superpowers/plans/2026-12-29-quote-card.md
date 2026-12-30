# Quote Card Restyle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Dot-matrix quote card on Home and both Android widgets, with one of 20 icons shuffled daily.

**Architecture:** Icon patterns and the date shuffle live in Dart. Home paints them directly; `HomeWidgetData` publishes each day's pattern as text, which `QuoteCardRenderer.kt` paints without knowing the icons.

**Tech Stack:** Flutter 3.47.4, Kotlin, `home_widget`.

**Spec:** `docs/superpowers/specs/2026-12-29-quote-card-design.md`

## Global Constraints
- Paper & Ink tokens from `lib/core/theme/app_colors.dart`, light and dark; Geist text.
- No title on any card; no coral line on the 4x1 widget.
- Quotes, their order, week dot meanings, tap target and midnight refresh stay as they are.

## Review Focus
- Icon missing (updated app not opened yet): the widget draws the card without it.
- Widget at its minimum height with the longest quote: text shrinks, the coral line gives way, then an ellipsis; nothing overlaps the dots.
- Dates before the shuffle epoch and across daylight-saving changes: still one icon per calendar day.
- Large system text on Home: the card grows instead of overflowing.
- Shuffle boundary: last icon of one cycle never equals the first of the next.

### Task 1: Icons and daily shuffle
**Files:** create `lib/features/home/quote_icons.dart`, `test/features/quote_icons_test.dart`
**Produces:** `QuoteIcon {String name; List<String> rows; bool hanging; String get encoded}`, `const quoteIcons`, `QuoteIcon dailyQuoteIcon(DateTime date)`. Encoding: rows joined by `/`, prefixed `^` when hanging.
- [x] Failing tests: 20 unique rectangular patterns; stable within a day; each 20-day cycle shows all 20; no two consecutive days match over 10 years; dates before the epoch work.
- [x] Implement with a seeded Fisher-Yates shuffle per cycle and UTC day numbers.

### Task 2: Publish the icon
**Files:** modify `lib/services/home_widget_service.dart`, its test, `home_screen.dart`
**Produces:** `HomeWidgetData.compute(..., required QuoteIcon Function(DateTime) iconFor)`; key `day{n}_icon`. Quote and source are published without added quotation marks or dash, as in the mockup.
- [x] Failing test, then implement.

### Task 3: Home card
**Files:** create `lib/features/home/widgets/quote_card.dart`, `test/features/quote_card_test.dart`; modify `home_screen.dart`, `home_screen_test.dart`
**Produces:** `QuoteCard({required MotivationQuote quote, required QuoteIcon icon})`, `DotIcon({required QuoteIcon icon, required Color color, double pitch = 3.2})`.
- [x] Failing tests: shows quote, author and the icon, no quotation-mark icon; long quote at 2x text on a 320 px screen does not overflow or run under the icon.

### Task 4: Android widgets
**Files:** modify `QuoteCardRenderer.kt`, `QuoteWeekWidgetProvider.kt`; replace `res/font/jetbrains_mono_regular.ttf` with `geist_regular.ttf`
- [x] Implement, build a debug APK, and render the real Kotlin code off-device at several sizes to compare with the mockup.

### Task 5: Docs and full check
**Files:** `design/DESIGN.md`, `docs/CHANGES.md` (P7), `plans/implementation-plan.html`
- [x] `flutter analyze`, full `flutter test`, then commit and push.
