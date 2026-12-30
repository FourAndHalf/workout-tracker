# Change record: endurance track, track fixes, Explore library and splits

This file records what changed, where, and how to prove each claim still
holds. Every claim has an ID. The ID points to an automated check, a named
test or a manual step. When you change any of these areas, re-run the checks
and update this file in the same commit.

## Verify everything

```bash
tool/verify_changes.sh                    # data checks, analyzer, named tests, full suite
tool/verify_changes.sh --regen            # + rebuild the Explore assets and diff them
tool/verify_changes.sh --screens          # + render Explore in dark and light to build/screens/
tool/verify_changes.sh --apk              # + build a release APK and report its size
tool/verify_changes.sh --regen --screens --apk   # everything
```

| Stage | What it proves | Run it alone |
|---|---|---|
| 1. Data checks | IDs `E*`, `L*`, `S*`, `D*` below. Written in Python, separate from the Dart code, so one catches the other's mistakes | `python3 tool/verify_assets.py` |
| 2. Regeneration (`--regen`) | Rebuilding from `tool/` with a random hash seed reproduces the current assets byte for byte | `python3 tool/build_library.py`, then `git diff assets/` |
| 3. Analyzer | No errors or warnings. The 10 existing `info` lints are allowed | `flutter analyze` |
| 4. Named tests | The Dart tests listed in this file | see the script |
| 5. Full suite | Nothing else regressed | `flutter test` |
| `--screens` | Every main screen renders in dark and light with real fonts, icons and photos, and with no overflow or exception | `flutter test tool/screens/render_screens_test.dart` |
| `--apk` | The app builds for Android; prints the APK size and the library's share | `flutter build apk --release` |

Requirements:
- **Always:** Flutter 3.47.x and Python 3.
- **`--regen` only:** Pillow, plus network access to `raw.githubusercontent.com`. Instead of network access, set `FEDB_DATASET` and `FEDB_CACHE` to a local copy of free-exercise-db. Byte-identical output also assumes the same Pillow/libwebp version (12.3 was used); another version can encode the photos slightly differently.
- **`--apk` only:** an Android SDK (`flutter config --android-sdk <path>`). The first build also downloads the NDK and CMake.

Last verified: 2026-11-26 (premium restyle). Results:
- 64 data checks pass (59 data, 5 design-token).
- Regenerated assets were not re-run for the restyle (no asset sources changed).
- Analyzer: 0 errors and 0 warnings.
- 213 tests pass.
- 22 screens render cleanly (11 dark, 11 light), including Home, Programs, the live workout, Progress and Nutrition.
- The Android release build succeeds (see §8).

---

## 1. Endurance track
*Commit `0d8b8c4`, merged in PR #3.*

New file: `assets/programs/endurance_run_8wk.json`. It is hand-authored, so
the JSON itself is the source. It is registered in
`ProgramRepository.bundledProgramAssets` and `pubspec.yaml`.

| ID | Claim | Verified by |
|---|---|---|
| E1 | An 8-week track with id `endurance-run-8wk` ships with the app | `verify_assets.py`; test *is bundled and selectable* |
| E2 | Each week has 7 days: 5 sessions and 2 rest days | `verify_assets.py`; test *has eight weeks of five sessions and two rest days* |
| E3 | Volume runs about 23 km to a week-7 peak above 40 km, with lighter weeks 4 and 8 | `verify_assets.py`; test *builds volume to a week-7 peak…* |
| E4 | No build week rises 25% or more over the week before | `verify_assets.py` |
| E5 | The block ends with a 10K time trial | `verify_assets.py`; test *ends with a 10K time trial* |
| E6 | Only the log modes `distance`, `time` and `reps` are used | `verify_assets.py`; test *uses only supported log modes…* |
| E7 | Exercise ids are unique | `verify_assets.py` |

Dart tests live in `test/features/endurance_track_test.dart`.

## 2. Fixes to the existing tracks and the app
*Same commit.*

| ID | Claim | Where | Verified by |
|---|---|---|---|
| F1 | Distance logging. `exercise_logs.distance_meters` is added by a schema v3→v4 migration that keeps old rows | `app_database.dart`, `tables/exercise_logs.dart` | test *distance column is added when upgrading from schema 3* |
| F2 | A run logs distance and time and shows the pace, e.g. 5 km in 27:30 shows 5:30 /km | `exercise_tile.dart` | test *a run logs distance and time and shows the pace* |
| F3 | Rest days (`type: "rest"`) are listed but can't be started, and they don't hold a week open | `program_model.dart` (`isRestDay`, `trainingDays`), `program_providers.dart` | tests *rest days never hold a week open*, *a rest day cannot be started* |
| E8 | The badminton track's 12 empty days are typed `rest`, so the track advances past week 1 | `badminton_mobility_strength.json` | `verify_assets.py`; test *badminton weeks advance without logging the rest day* |
| F4 | The rest timer uses each block's `restSeconds`; `0` skips it | `active_workout_provider.dart` | tests *a block with zero rest skips the timer*, *an interval block rests for its own recovery* |
| F5 | Week focus, day type, instructions and duration, and exercise instructions and side, are parsed and shown instead of being dropped | `program_model.dart`, `day_detail_screen.dart` | test *new model fields survive a JSON round trip* |
| F6 | Time estimates prefer an authored duration and size distance, timed and bodyweight work separately | `flux_widget_service.dart` | tests in group *estimateWorkoutMinutes* |
| F7 | Session detail shows DIST/TIME for runs and no longer labels weighted sets as timed | `session_detail_screen.dart` | test *runs show distance, time and pace; lifts keep KG and REPS* |
| F8 | The Progress tab charts weekly distance and average pace | `progress_screen.dart`, `WorkoutRepository.getWeeklyEndurance` | tests *weekly endurance totals distance…*, *weekly distance card…* |
| F9 | A real version-3 database **file** upgrades to version 4 and keeps its sessions and sets | `app_database.dart` | test *an on-disk version 3 database upgrades without losing data* |

## 3. Explore: muscle library
*Commits `96cb9ae` and `2d529cd`, PR #4.*

Sources, written for this app:
- `tool/library_muscles.py`: the muscle map, the picks, and a note per part.
- `tool/library_cues.py`: the form cues.

`tool/build_library.py` turns these, plus free-exercise-db, into:
- `assets/library/library.json`
- `assets/library/img/*.jpg`

**Edit the sources, never the generated JSON.**

| ID | Claim | Verified by |
|---|---|---|
| L1 | 14 muscle groups and at least 150 exercises (currently 181) | `verify_assets.py`; test *covers the main muscle groups…* |
| L2 | Every pick resolves to an exercise | `verify_assets.py`; test *every pick points at a real exercise…* |
| L3 | Every part has at least 2 gym picks and at least 2 home picks | `verify_assets.py`; test *every muscle has picks for both gym and home* |
| L4 | Rep ranges are formatted `lo–hi`, with timed holds marked `s` | `verify_assets.py` |
| L5 | Every exercise has photos on disk | `verify_assets.py` |
| L6 | Every exercise has a cue and steps | `verify_assets.py` |
| L7 | Home picks avoid barbells, cables, machines and EZ-bars | `verify_assets.py`; test *home picks avoid…* |
| L8 | Photos are credited as public domain, and at least 8 studies are cited over https | `verify_assets.py`; test *credits the photo source and cites studies* |
| L9 | Photos are WebP (quality 76) and stay under a 7 MB budget (currently 5.7 MB, down from 8.4 MB as JPEG) | `verify_assets.py` |
| L10 | Assets regenerate byte-identically, independent of the hash seed | `verify_changes.sh --regen` |
| U1 | Picking a muscle and part updates the picks; the evidence note opens from the Latin name | tests *opens on Chest…*, *a part of the muscle shows its own picks…* |
| U2 | Gym/Home swaps the picks | test *switching to Home swaps in equipment-free picks* |
| U3 | An opened card shows start/finish photos, the cue, steps and a video link | test *opening a card shows photos, the cue, steps and muscles* |
| U4 | Search matches exercise names and equipment | tests *search finds exercises…*, *search matches names and equipment* |
| U5 | The body figure draws every muscle and part, flips to the side where a part shows, and tapping selects the muscle under the finger | tests *every muscle and part can be found on the figure*, *tapping the body figure…*, *choosing a muscle that lives on the back flips the figure* |
| U6 | The library sheet opens from a workout (the info button on split exercises) | test *the exercise sheet opens from anywhere in the app* |
| U7 | The bottom navigation has 5 tabs, including Explore | test *bottom nav has 5 tabs…* |

## 4. Explore: gym and home splits
*Same commits. The source is `tool/library_splits.py`; the output is `assets/programs/split_*.json`.*

| ID | Claim | Verified by |
|---|---|---|
| S1, S7 | 8 splits: 4 gym and 4 home | `verify_assets.py`; test *there are four gym and four home splits* |
| S2 | Gym splits use only gym picks; home splits use only home picks | `verify_assets.py` (per split); test *…is a four-week block built from library exercises* |
| S3 | Each split is 4 weeks with unique exercise ids | `verify_assets.py` |
| S4 | Sets per week run: same, same, more (week 3), then a deload below 75% (week 4) | `verify_assets.py`; test *…progresses through the block and deloads in week 4* |
| S5 | The stored weekly sets per muscle match a fresh recount from week 1 | `verify_assets.py` |
| S6 | Effective sets = direct + indirect × ½, or × ¼ for shoulders (only the front head is helped by pressing) | `verify_assets.py` |
| S8 | The upper/lower and push/pull/legs splits give chest, back, quads, hamstrings, biceps and triceps 10–25 effective sets a week | test *push/pull/legs and upper/lower reach 10-20 sets…* |
| S9 | "Use this split" makes the split the active program and opens it in Programs; the Programs switcher links back to the splits | tests *a split shows its week, volume and can be started*, *the Programs switcher links back to the splits* |
| S10 | End to end: pick a split in Explore, start day A from Programs, log all 19 sets through the UI (straight sets, a superset and three timed planks), finish. Every set is stored against the split, Programs moves on to day B, and History lists the session | test *a split can be started and a full session logged* (`test/features/split_session_test.dart`) |

## 5. Visual design (Explore)
*Commit `2d529cd`.*

These items are judged by eye. The behaviour behind them is pinned by the U* tests.

| ID | Claim | Manual check |
|---|---|---|
| V1 | ~~The body figure is drawn from scratch with spline outlines.~~ Superseded by §6b: anatomical SVG paths. Still true: a coral glow and crosshair guides that aim at one side of paired muscles | Open Explore and choose Shoulders → Side delts. The glow sits on the outer delts and the crosshair targets the left one |
| V2 | ~~Coral is used only in Explore.~~ Superseded by §6: coral is now the app-wide accent, with adoption tracked in `design/DESIGN.md` §9 | See §6 |
| V3 | Layout: the figure on the left; the title and FRONT/BACK-tagged part rows on the right; GYM/HOME beside "Recommended" | Compare against the reference screenshots at 390 px wide |
| V4 | Cards show a thumbnail, a TOP PICK tag and a focus meter (3 bars = primary, 2 = assists) | Look at any muscle's picks |
| V5 | No layout overflow at 390 px wide | `--screens` fails on any overflow or exception |
| V6 | Light and dark themes both look right | `--screens` writes `dark_*.png` and `light_*.png` to `build/screens/`; compare them side by side |
| V7 | Wrapped muscle labels on a split day never start a line with "·" | `build/screens/*_5_split_detail.png` |

## 6. App-wide design system and coral accent
*Branch `claude/endurance-fitness-tracker-bkq1lo`, after PR #4.*

`design/DESIGN.md` was rewritten. It had been a finance-app ("Money Matters")
design document; it is now this app's design system. It keeps the
Pearl Ledger foundations the code already used and makes coral the single
app-wide accent, with rules for where it goes and where it never goes.

| ID | Claim | Verified by |
|---|---|---|
| D1 | All six coral tokens (`accent`, `accentText`, `accentFill`, `accentFillEnd`, `onAccent`, `accentContainer`) exist in both themes in `lib/core/theme/app_colors.dart` | `verify_assets.py` (reads the Dart source) |
| D2 | Every coral pairing the design doc promises meets WCAG AA: 4.5:1 for text, 3:1 for graphics. This fixed two failures shipped in PR #4: light coral text was 3.27:1, and white on dark-mode coral was 2.57:1 | `verify_assets.py` recomputes the contrast; the check fails if the old light value is put back |
| D3 | Every coral value in the code appears in `design/DESIGN.md`, so the doc and the theme can't drift apart | `verify_assets.py` |
| D4 | The shared coral widgets (`MicroLabel`, `AccentChip`, `CompactToggle`, `OutlinePill`, `accentGradient`) live in `lib/core/widgets/accent.dart`, so any screen can use them | analyzer, full suite |
| D5 | Explore uses `accentText` for coral text and `onAccent` on coral fills; `accent` is kept for graphics | `--screens` images; `grep -rn "tokens.accent\b" lib/features/explore` shows graphics only |
| D6 | ~~Screens outside Explore aren't restyled yet.~~ Done in D7 | n/a |
| D7 | Coral is rolled out to every screen: the Home *Start* and today ring, the Programs chip / next day / *Start*, day *Start* and *Finish*, session progress, the running countdown ring, current chart bars, the Nutrition camera tile, and the Android widget's today ring. `AccentButton` is the shared main action | test *every screen has at most one coral main action, in place* (`test/core/design_rules_test.dart`); `--screens` renders all 11 screens in both themes |
| D8 | A disabled main action is a quiet outline, not coral | test *a disabled main action is a quiet outline, not coral* |
| D10 | Removed `test/zz_fig_test.dart`, a temporary rendering harness committed by mistake with the Explore polish (`2d529cd`). It wrote to a session-only temp folder, so it would fail on other machines. Its job is done by `tool/screens/render_screens_test.dart` | `grep -rn "tmp/claude" test tool lib` finds nothing |
| D9 | Fixed while rolling out: the workout's "Reached failure" switch hid its tap ripple (Flutter asserted, because a `ListTile` sat on a coloured panel). Explore's expandable rows had the same pattern. All now sit on their own transparent `Material` | The design-rules test, which runs a live workout with to-failure sets |

## 6c. Premium restyle ("Paper & Ink")
*Branch `feature/premium-restyle`.*

The visual system was reworked for a more premium feel. Coral keeps its
meaning; everything around it got quieter. `design/DESIGN.md` §1–§7 and §9
describe the result.

| ID | Claim | Verified by |
|---|---|---|
| P1 | Words are set in Geist (OFL, bundled at 400/500/600 with its licence in `assets/fonts/Geist-OFL.txt`); JetBrains Mono is kept for figures only (`AppText.metric*`) | test *sets Geist for text, mono for figures, and an ink primary* (`test/core/theme/app_theme_test.dart`) |
| P2 | New warm paper / near-black neutrals; every text pairing in the DESIGN.md contrast table still meets 4.5:1 and coral graphics 3:1 | `verify_assets.py` D2/D3; contrast table in DESIGN.md §2 |
| P3 | Coral controls and selected chips are flat: no glows. A selected filter chip is solid ink, never coral | test *a selected chip is solid ink, never coral, and has no glow* (`test/core/design_rules_test.dart`) |
| P4 | Home KPIs are a 2 × 2 grid, so every figure stays whole on a 390 px phone (the old strip cut *Volume* and hid *Sets* off-screen) | test *every KPI sits whole on a phone-width screen* (`test/features/home_screen_test.dart`) |
| P5 | The live workout is one box deep: exercises inside a block are hairline-separated, steppers are borderless wells | `--screens` image `*_0c_live_workout.png` |
| P6 | The screen renderer now blurs shadows as a device does (`flutter_test` paints them as hard slabs by default, which looked like a coloured ledge under buttons and cards) | `tool/screens/render_screens_test.dart` sets `debugDisableShadows = false` |
| P7 | Quote card on Home and both Android widgets restyled: Paper & Ink colours, Geist, and one of 20 dot-matrix icons that changes daily (all 20 before any repeats) | `test/features/quote_icons_test.dart`, `test/features/quote_card_test.dart`, `test/services/home_widget_service_test.dart` |

## 6d. Milestone reward tokens (Calibrated Foundry Plates)
*Milestone tokens feature.*

Researched and implemented the **Calibrated Foundry Plates** digital reward token system (`docs/MILESTONE_TOKENS.md`) aligned with the Paper & Ink design system (`design/DESIGN.md` §2, §9).

| ID | Claim | Where | Verified by |
|---|---|---|---|
| M1 | Progression follows `[1, 5, 10, 25, 50, 75, 100]` and every `50` thereafter (`150, 200, ...`); Drift `milestone_tokens` table (schema v7) backfills existing sessions and survives restarts and partial `clearUserDataSince` clears | `milestone_token.dart`, `milestone_token_repository.dart`, `app_database.dart` | `test/data/milestone_token_test.dart`, `test/data/milestone_token_repository_test.dart` |
| M2 | Vector `PlateTokenGraphic` / `PlateTokenPill`, offscreen `dart:ui` PNG card renderer (`1080×1350`), and `PlatformTokenExportService` + Android `FileProvider` share bridge | `plate_token.dart`, `token_card_renderer.dart`, `token_export_service.dart`, `MainActivity.kt` | `test/services/token_export_service_test.dart` |
| M3 | Home `_MilestoneModule` displays earned plate miniatures and navigates to `/tokens` (`MilestoneVaultScreen` + `TokenDetailSheet`, respecting 1-champagne & 1-coral budgets) | `dashboard_stats.dart`, `milestone_vault_screen.dart`, `router.dart` | `test/features/home_screen_test.dart`, `test/features/tokens/milestone_vault_screen_test.dart`, `test/core/design_rules_test.dart` |
| M4 | Workout completion mints and forwards milestone metadata through `CrewSyncService`, `CrewService`, `CrewNotifier`, `CrewScreen` (member pills, token sheet, feed unlock badge), and Supabase migration `002_milestone_tokens.sql` | `active_workout_provider.dart`, `crew_model.dart`, `crew_sync_service.dart`, `crew_service.dart`, `crew_providers.dart`, `crew_screen.dart`, `002_milestone_tokens.sql` | `test/features/crew/crew_milestone_tokens_test.dart`, `test/features/crew_screen_test.dart`, `test/core/design_rules_test.dart` |

## 6b. Explore body figure: anatomical SVG
*Branch `claude/endurance-fitness-tracker-bkq1lo`.*

The hand-drawn spline figure was replaced with the same kind of anatomical SVG
the reference site uses. The paths come from react-native-body-highlighter
3.2.0 (MIT, © 2022 ELABBASSI Hicham), extracted as text by
`tool/build_anatomy.py` into `lib/features/explore/widgets/anatomy_paths.g.dart`
and parsed at run time with `path_drawing`. No JavaScript from the package is
run.

| ID | Claim | Verified by |
|---|---|---|
| B1 | The generated file holds front and back outlines plus every muscle shape the figure maps | `verify_assets.py` A1 |
| B2 | Every muscle and every part in the library is drawn on a view; the expected view is chosen (triceps, rear delts, glute med → back; upper chest → front) | test *every muscle and part can be found on the figure* |
| B3 | Taps land on the muscle under the finger in view coordinates (chest, quads, core) and empty space does nothing | test *tapping the body figure selects the muscle under the finger* |
| B4 | The MIT licence is bundled, matches `third_party/react-native-body-highlighter/LICENSE`, is registered once on the licences page. ~~The credit also shows under "How these picks were chosen".~~ That section was removed (B10) | `test/core/third_party_licenses_test.dart`; `verify_assets.py` A2 |
| B5 | Highlights for all 28 muscle parts sit on the right anatomy in both themes; the glow stays inside the figure | `--screens` (`*_1_shoulders.png`, `*_2_glutes_back.png`); by eye |

| B6 | Changing the part or the muscle on the same view glides: the highlights cross-fade and the target slides (480 ms) instead of restarting. ~~Flipping FRONT/BACK cross-fades.~~ Superseded by B9 | `build/fig` frame strip by eye; tests *tapping the body figure…*, *choosing a muscle that lives on the back flips the figure* |
| B7 | The muscle title, parts and recommendations cross-fade (`SmoothSwap`, 280 ms) when the muscle, part or GYM/HOME changes | test *switching muscles cross-fades instead of jumping* |
| B8 | An opened card or sheet shows the exercise photos once, at the top, alternating start and finish photos on their own (1.8 s hold, 450 ms fade), with no START/FINISH labels over them; a tap flips at once; the card thumbnail hides while open | test *an open card shows its photos once, at the top, alternating*; the sheet test checks one photo above the title |
| B10 | The "How these picks were chosen" section at the end of Explore's picks is removed, at the user's request. It held the picks, photo and anatomy credits and the research links; the anatomy MIT licence stays on the licences page | test *the picks list ends without a sources section* (`test/features/explore_test.dart`) |
| B9 | The FRONT/BACK switch under the figure is removed; the side follows the muscle or part. Changing side turns the figure about its spine (640 ms, perspective, no cut) | tests *choosing a muscle that lives on the back flips the figure* (also checks the switch is gone) and *the figure turns smoothly between front and back* |

To regenerate the paths: download `react-native-body-highlighter` from npm,
unpack it into an empty folder, and run
`python3 -I tool/build_anatomy.py <folder>/package/`.

## 7. Research claims shown in the app

Each note in the app paraphrases one of these sources. To verify a note,
open its source.

| Shown in | Claim | Source |
|---|---|---|
| Chest → Upper chest | Upper-chest EMG peaks at a bench angle around 30°; past about 45° the front delts take over | https://pmc.ncbi.nlm.nih.gov/articles/PMC7579505/ |
| Chest → Mid chest | Push-ups at a similar relative load gave hypertrophy similar to the bench press | https://pmc.ncbi.nlm.nih.gov/articles/PMC5812864/ |
| Shoulders | Front delts are highest in the overhead press; side delts in the lateral raise; the reverse pec deck beats the lateral raise for rear delts | https://pmc.ncbi.nlm.nih.gov/articles/PMC7706677/ |
| Hamstrings → Knee flexion | The seated leg curl gave about 1.5× the hypertrophy of the prone curl (14% vs 9%) | https://pmc.ncbi.nlm.nih.gov/articles/PMC7969179/ |
| Hamstrings → Hinge | Hinges bias the biceps femoris long head and semimembranosus; curls bias the semitendinosus | https://www.strongerbyscience.com/exercise-selection-hamstrings/ |
| Glutes → Glute max | Step-ups showed the highest glute max activation, ahead of hip thrusts, deadlifts, lunges and squats | https://pmc.ncbi.nlm.nih.gov/articles/PMC7039033/ |
| Core → Obliques | Side planks gave the highest oblique activity among planks | https://pmc.ncbi.nlm.nih.gov/articles/PMC7345922/ |
| Triceps → Long head | Overhead extensions grew more triceps than pushdowns over 12 weeks | https://brookbushinstitute.com/articles/exercise-range-of-motion-and-hypertrophy |
| Calves → Gastrocnemius | Lengthened partials grew more gastrocnemius than shortened partials | https://www.gymnoteplus.com/blog/stretch-mediated-hypertrophy (Kassiano et al. 2023) |
| Back → Lats | Grip width barely changes lat activation in pulldowns | https://www.shred.app/thinking/pull-up-grip-width-muscle-activation |
| Splits (10–20 sets, about twice a week) | Weekly volume and frequency recommendations | https://pmc.ncbi.nlm.nih.gov/articles/PMC8884877/, https://pubmed.ncbi.nlm.nih.gov/30558493/ |

~~The app also lists these sources under *Explore → How these picks were chosen*.~~ That section was removed at the user's request (B10); the sources are now listed only here and in `assets/library/library.json`.

## 8. Android build and app size

The release build was run on 2026-11-22 with `flutter build apk --release` on Flutter 3.47.4, Android SDK platform 36 and NDK r28c.

| Build | Size |
|---|---|
| Universal APK (all three CPU types) | 78.9 MB |
| arm64-v8a, what most phones get from the Play Store | 33.5 MB |
| armeabi-v7a | 31.5 MB |
| x86_64 | 35.1 MB |

About 68 MB of the universal APK is the Flutter engine and app code compiled once per CPU type, so publish an app bundle (`flutter build appbundle`) or split per ABI. The Explore library adds 5.7 MB of photos and 0.3 MB of JSON.

For comparison, `main` without Explore builds to 27.5 MB for arm64, so Explore costs a typical install **6.0 MB**: 5.7 MB of photos plus JSON and code. Both builds print the same Gradle notice asking some plugins to migrate to Built-in Kotlin. That notice comes from the plugins, not this app, and it doesn't block the build.

## 9. Not verified

These still need a person or a Mac:
- Installing and using the APK on a real phone (the build itself is verified above).
- An iOS build. This needs macOS and Xcode.
- Feel checks no test can make: whether the figure's tap targets are comfortable on a small screen, and whether the photos load quickly enough on a slow phone.

## Keeping this file honest

1. **A data or rule change** (picks, splits, endurance volume): edit the
   `tool/` sources or the JSON, then run `tool/verify_changes.sh --regen`.
   If a check fails on purpose, update the check and the row here in the
   same commit.
2. **A new behaviour:** add a row with a new ID. Point it at a test, or add
   a check to `tool/verify_assets.py`.
3. **Something deliberately removed:** strike through the row rather than
   deleting it, and say why.
