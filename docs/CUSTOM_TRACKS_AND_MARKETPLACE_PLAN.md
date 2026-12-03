# Research, Compatibility & Implementation Plan: Optional Workout Tracks, Custom Track Builder & Workout Marketplace

**Status**: Pre-Implementation Technical Plan  
**Baseline Working Tree**: Builds on top of the existing codebase including uncommitted Milestone Tokens (`002_milestone_tokens.sql`, Drift `schemaVersion == 7`, `lib/features/tokens/`, `lib/features/crew/`, `lib/features/home/`, `lib/router.dart`, `test/core/design_rules_test.dart`). All new work preserves and extends this baseline without conflicting with `002_milestone_tokens.sql` or Drift v7.

---

## A. Exact Technical Requirements & Architecture

### 1. Non-Negotiable Constraints & Canonical Commands

1. **Zero Pre-Enrolled Tracks for Fresh Users (R2)**:
   - Fresh installs and users with no saved tracks/history start with `selectedProgramId == null` and `0` rows in `db.programs`.
   - Never auto-seed `ProgramRepository.bundledProgramAssets` into SQLite on fresh startup, and never silently fall back to `ProgramRepository.defaultProgramId` (`'ffts-4week'`) when `selectedProgramId` is null or unknown.
2. **Explore Splits Relocation (R2)**:
   - Remove the `Splits` tab, `SlidingSegmentedControl(['Muscles', 'Splits'])`, `SplitsView`, and `startOnSplits` flow from `ExploreScreen` (`lib/features/explore/`).
   - Preserve the entire Explore Muscle Library, `BodyFigure`, `RecommendationCard`, `ExerciseDetailBody`, `ExercisePhotos`, `showExerciseDetailSheet`, `libraryProvider`, and `assets/library/**` intact.
   - Move all 8 bundled splits (`assets/programs/split_*.json`) alongside the 4 bundled programs (`program_full.json`, `mobility_10min.json`, `badminton_mobility_strength.json`, `endurance_run_8wk.json`) into the unified **Prebuilt Workouts & Splits** section of the Workout Catalog / Marketplace (`/catalog`). Keep `assets/programs/split_*.json` on disk so `tool/verify_assets.py` continues passing.
3. **Backward Compatibility for Existing Users (R2)**:
   - Existing users upgrading from Drift `schemaVersion <= 7` to `8` must retain all rows in `programs`, `workout_sessions`, `exercise_logs`, and `milestone_tokens` with zero data loss.
   - If an upgrading user has existing `workout_sessions` or `programs` rows and no `selected_program_id` in `SharedPreferences` (because old builds did not write `selected_program_id` until the user switched tracks), a one-time sentinel-gated (`legacy_program_reconciliation_done_v1`) startup reconciliation preserves/hydrates their active track (only hydrating bundled IDs from `bundledProgramAssets`/`bundledSplitAssets`, or selecting an existing `db.programs` row—never falling back to `defaultProgramId` for deleted/unknown custom IDs) and persists `selected_program_id`. Once `legacy_program_reconciliation_done_v1 == true`, deleting the last track never triggers re-enrollment on future launches.
   - Restoring a backup (`BackupRepository.restoreBackup` / `RestoreGateScreen`) invalidates `databaseProvider`, `programRepositoryProvider`, `backupRepositoryProvider`, `availableProgramsProvider`, `currentProgramProvider`, `nextWorkoutDayProvider`, `dashboardAnalyticsProvider`, and `milestoneCollectionProvider`, and re-runs startup reconciliation so restored `schemaVersion <= 7` backups migrate and surface tracks immediately without a process kill.
4. **Custom Tracks & Immutable History Snapshots (R3)**:
   - Support creating, editing, cloning/remixing, and deleting custom tracks locally—both **single-week repeating splits** (`isRepeatingSplit = true`) and **multi-week programs** (`isRepeatingSplit = false`)—using the Exercise Library (`libraryProvider`) and custom exercise entries across all `logMode`s (`weightReps`, `repsOnly`, `time`, `distance`, `cumulative`, `failure`) and all block types (`straight`, `superset`, `triSet`, `giantSet`, `dropSet`, `restPause`, `warmup`, `mobility`, `strength`, `conditioning`, `circuit`, `endurance`, `intervals`, `recovery`, `cooldown`) with per-block `restSeconds` (including `0`).
   - Editing or deleting any track **must never corrupt or lose** historical `WorkoutSessions`, `ExerciseLogs`, `HistoryScreen`, `SessionDetailScreen`, `ProgressScreen`, `DashboardAnalytics`, or `CrewSyncService` payloads.
5. **Workout Marketplace Without Live Remote Deployment (R4)**:
   - Deliver `supabase/migrations/003_workout_marketplace.sql` (sequential after `002_milestone_tokens.sql`) defining marketplace tables, immutable version snapshots, import tracking, moderation/reporting, indexes, RLS policies, and `SECURITY DEFINER` RPCs.
   - Deliver client repository, `MarketplaceService` (`SupabaseMarketplaceService`, `UnconfiguredMarketplaceService`, `InMemoryMarketplaceService`), offline SQLite cache (`MarketplaceCache`), and UI flows for discovering, importing, publishing, updating versions, and reporting tracks—fully verifiable via unit and widget tests without requiring live remote Supabase deployment.
6. **Design System Compliance (`design/DESIGN.md` & `test/core/design_rules_test.dart`)**:
   - Maintain 5 bottom-nav tabs (`Home · Programs · Explore · Progress · Nutrition`).
   - Enforce **at most 1 enabled coral `AccentButton` per screen**, `accentText` for coral text, `onAccent` on coral fills, solid ink `primary` for selected `AccentChip`s, `Geist` for prose, and `JetBrains Mono` (`AppText.metric*`) for figures only.
7. **Canonical Build, Analysis, Data-Check, and Test Commands**:
   - Environment note: in restricted sandboxes, Flutter CLI needs writable `HOME`/`XDG_CONFIG_HOME`, and `flutter test` needs `NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost` so the VM/test WebSocket listener is not proxied.
   - **Drift codegen**: `dart run build_runner build --delete-conflicting-outputs`
   - **Asset & token integrity checks**: `python3 tool/verify_assets.py`
   - **Static analyzer**: `flutter analyze --no-pub`
     *(Pre-existing uncommitted Milestone-Tokens workspace state: 0 errors, 14 pre-existing `info` lints, and 1 pre-existing warning in `test/features/tokens/milestone_vault_screen_test.dart:26:10` [`unused_element_parameter`]. New/modified files must introduce 0 errors and 0 new warnings.)*
   - **Full test suite**: `flutter test`
     *(Pre-existing uncommitted Milestone-Tokens workspace state: 302 passing tests and 5 pre-existing failures: `test/features/crew_challenger_regression_test.dart:512` [stale `PRAGMA user_version == 6` — updated in M1 to match `db.schemaVersion` = 8], `test/features/active_workout_provider_test.dart:171` [missing `databaseProvider` override for `MilestoneTokenRepository`], and `test/features/tokens/milestone_vault_screen_test.dart:161, 251, 363`. Verification gate requires 0 regressions across all 302+ baseline-passing tests, `crew_challenger_regression_test.dart` passing at v8, and 100% pass on all new/updated tests.)*
   - **Design rules & visual render smoke test**:
     - `flutter test test/core/design_rules_test.dart`
     - `flutter test tool/screens/render_screens_test.dart`

---

### 2. Cross-Feature Compatibility Matrix (R1)

| Subsystem | Current Behavior / Coupling | Required Change & Compatibility Contract |
|---|---|---|
| **Startup & App Config** (`lib/app.dart`) | `loadAppStartupConfig()` forces `selectedProgramId = prefs.getString(...) ?? ProgramRepository.defaultProgramId`. | Change `AppStartupConfig.selectedProgramId` to `String?`. Return `prefs.getString(selectedProgramPreferenceKey)` (`null` when unset). Run one-time sentinel-gated (`legacy_program_reconciliation_done_v1`) reconciliation on startup via `ProgramRepository.reconcileLegacyInstallIfNeeded`. |
| **Program Selection & Providers** (`lib/features/program/program_providers.dart`) | `initialProgramIdProvider` defaults to `'ffts-4week'`. `SelectedProgramNotifier` is `Notifier<String>`. `availableProgramsProvider` eagerly writes all 4 bundled JSONs to SQLite. `currentProgramProvider` calls `loadBundledProgram` (falls back to `'ffts-4week'`). | `initialProgramIdProvider` is `Provider<String?>((ref) => null)`. `SelectedProgramNotifier` extends `Notifier<String?>` with `select(String? id)` (removes pref on `null`). Keep `availableProgramsProvider` as the canonical provider name (reading `repo.getSavedTracks()`, returning `[]` on fresh install; alias `savedTracksProvider` to it so `program_wheel_switcher_test.dart` overrides remain compatible). `currentProgramProvider` is `FutureProvider<ProgramModel?>`, reading `repo.getSavedTrackById(id)` and returning `null` if unset/deleted. Add `programByIdProvider(id)` (returns `currentProgramProvider` when matching `programId`, else `repo.getSavedTrackById(id)`). |
| **Program Repository** (`lib/data/repositories/program_repository.dart`) | `loadBundledProgram` writes to `db.programs` and falls back to `defaultProgramId`. No custom/marketplace CRUD or delete. | Separate read-only asset catalog methods (`getBundledCatalogPrograms()`, `getBundledCatalogSplits()`, `loadBundledAssetById(id)`) from explicit enrollment (`enrollBundledTrack(id)`). Add `getSavedTracks()` (filters `isEnrolled == true` and merges `Programs` columns onto parsed JSON), `getSavedTrackById(id)` (merges columns), `saveCustomTrack(...)`, `cloneTrackToCustom(...)`, `saveMarketplaceTrack(...)`, `deleteSavedTrack(id)`, and sentinel-gated `reconcileLegacyInstallIfNeeded(...)`. |
| **Programs Tab** (`lib/features/program/program_list_screen.dart`) | Always assumes non-null `ProgramModel`, shows `_TrackSwitcher` with `'Splits'` chip linking to `/explore?tab=splits`, hides switcher if `programs.length < 2`. | Gate empty state on `currentProgramProvider` resolving to `null` (preserving `program_viewer_test.dart` / `day_detail_active_workout_test.dart`). Omit `EmptyState.actionLabel` (avoiding duplicate buttons) and render 1 coral `AccentButton("Browse Workouts & Splits")` -> `/catalog` + 1 neutral `OutlinedButton("Create Custom Track")` -> `/track-builder`. When `program != null`, remove `programs.length < 2` hide guard in `_TrackSwitcher` so `+ Browse` (`/catalog`), `+ Create` (`/track-builder`), and active-track manage actions (Edit, Clone, Publish [custom only], Remove) stay accessible even with 1 track. Support `Cycle N · Repeating split` header for `isRepeatingSplit` tracks. |
| **Home Dashboard** (`lib/features/home/home_screen.dart`) | `_TodayCard` renders `"No workout due"` with disabled `"Start workout"` if `next == null`, because a program is always loaded. | Gate empty state on `currentProgramProvider` resolving to `null` (and no active workout): `_TodayCard` renders `"GET STARTED"` / `"No track selected"` with a single coral `AccentButton("Choose a track")` -> `/catalog` and a secondary icon button (`plus`) -> `/track-builder`. When a track is active, behavior is unchanged. |
| **Explore Tab** (`lib/features/explore/*`) | Has `Muscles \| Splits` segmented control, `SplitsView`, `SplitDetailScreen`, `exploreSplitsProvider`. | Remove `Splits` tab, `SplitsView`, `SplitDetailScreen`, `exploreSplitsProvider`, and `startOnSplits`. `ExploreScreen` renders `MuscleLibraryView` directly. Keep `libraryProvider`, `exploreSettingProvider`, `exploreMuscleProvider`, `exploreRegionProvider`, `BodyFigure`, `RecommendationCard`, `showExerciseDetailSheet` 100% intact. |
| **Exercise Library** (`assets/library/library.json`, `lib/data/models/library_model.dart`) | Used read-only by Explore and `showExerciseDetailSheet`. | Exposed via `libraryProvider` to the Custom Track Builder's Exercise Picker (`ExercisePickerSheet`) to search/filter 181+ exercises and auto-fill `libraryId`, `name`, `logMode`, `targetSets`, and `repScheme` while always minting a fresh unique `exercise.id` instance. |
| **Workout Execution** (`lib/features/workout/providers/active_workout_provider.dart`, `day_detail_screen.dart`) | `initDay` defaults `programId = 'ffts-4week'` and calls `startSession(programId, weekId, dayId, dayName)`. `DayDetailScreen` reads `currentProgramProvider` and calls `locateDay`. | `DayDetailScreen` watches `programByIdProvider(widget.programId)` (uses `currentProgramProvider` when matching `programId`, else DB lookup) and renders a calm not-found/empty state if `program == null` or `weeks`/`days` are empty (guarding `locateDay` against `StateError`). Pass `programName`, `weekTitle`, `trackVersion`, and `daySnapshotJson` to `startSession(...)`. `_enqueueCrewActivity` uses `session.programName ?? program?.programName ?? ''`. Block editing/updating/deleting the running track while `activeWorkoutSessionProvider?.programId == programId`. |
| **History & Session Detail** (`lib/features/history/*`) | Queries `workout_sessions` + `exercise_logs` directly; never joins `programs`. | Already decoupled at exercise level (`exercise_logs` stores `exerciseName`, `blockType`, `logMode`, `targetReps`). Adding `programName`, `weekTitle`, `trackVersion`, `daySnapshotJson` on `WorkoutSessions` guarantees full session/track context remains readable even after track edits or deletion. |
| **Progress & Analytics** (`lib/features/progress/*`, `lib/features/home/home_providers.dart`) | Aggregates `workout_sessions` and `exercise_logs` globally across all tracks. | Works seamlessly with 0 tracks (empty state links to `/programs`) and with custom/marketplace tracks. `strengthTrendExerciseNames` already supports non-library custom exercise names via `_compoundLiftPattern`. |
| **Local Backup & Restore** (`lib/data/repositories/backup_repository.dart`, `lib/services/backup_archive_service.dart`, `lib/features/onboarding/restore_gate_screen.dart`) | Archives entire `fitness_tracker.sqlite` + `SharedPreferences` + photos. `restoreBackup` swaps DB & prefs without invalidating Riverpod providers. | Automatically includes `Programs`, `WorkoutSessions` snapshots, `MarketplaceCache`, and `selected_program_id`. After `restoreBackup` succeeds in `RestoreGateScreen` (and any restore flow), invalidate `databaseProvider` and program/analytics providers and re-run `reconcileLegacyInstallIfNeeded` so restored `schemaVersion <= 7` backups migrate and appear immediately. `AppDatabase.clearUserData()` preserves `Programs` and clears `MarketplaceCache`. |
| **Home Screen Widgets** (`lib/services/home_widget_service.dart`, `lib/services/flux_widget_service.dart`) | `HomeWidgetData.compute` uses `trainingDays` + quotes. `FluxWidgetData.compute` handles `nextWorkoutName == null` (`"No workout planned"` / `"Open app"` / `"fitnesstracker:///"`). | Zero breakage when `selectedProgramId == null`. |
| **Training Crew & Milestone Tokens** (`supabase/migrations/001_*.sql`, `002_*.sql`, `crew_service.dart`, `crew_sync_service.dart`, `milestone_token_repository.dart`) | Crew syncs workout activity summaries (`programName`, `dayName`, `workoutKind`, `earnedMilestones`). | `WorkoutActivityPayload.fromSessionLogs` receives `session.programName ?? program?.programName ?? ''`, ensuring custom/edited/deleted tracks sync cleanly to Crew. `003_workout_marketplace.sql` uses separate `marketplace_*` tables and does not modify Crew/Milestone tables or RPCs. |
| **Routing** (`lib/router.dart`, `lib/features/home/main_navigation_scaffold.dart`) | `/explore` accepts `?tab=splits` and `split/:programId`. `/programs/:programId/:dayId` captures 3-segment `/programs/...` routes. | Update `/explore` to `ExploreScreen()`. Add root-navigator routes (`/catalog`, `/catalog/:source/:trackId`, `/track-builder`, `/track-builder/:programId`) so they never collide with `/programs/:programId/:dayId` or `MainNavigationScaffold._visibleDayId`. |

---

### 3. Detailed Subsystem Specifications

#### 3.1. Drift Schema v8 & Data Models (`R2`, `R3`)

**File**: `lib/data/database/tables/programs.dart`  
Preserve existing columns (`id`, `name`, `sourceNote`, `jsonData`, `createdAt`) and primary key `{id}`. Add:
- `TextColumn get sourceType => text().withDefault(const Constant('bundled'))();` — `'bundled' | 'custom' | 'marketplace'`
- `TextColumn get trackKind => text().withDefault(const Constant('program'))();` — `'program' | 'split'`
- `BoolColumn get isRepeatingSplit => boolean().withDefault(const Constant(false))();`
- `BoolColumn get isEnrolled => boolean().withDefault(const Constant(true))();`
- `IntColumn get localVersion => integer().withDefault(const Constant(1))();`
- `TextColumn get sourceTrackId => text().nullable()();`
- `TextColumn get marketplaceTrackId => text().nullable()();`
- `IntColumn get marketplaceVersion => integer().nullable()();`
- `TextColumn get authorUserId => text().nullable()();`
- `DateTimeColumn get updatedAt => dateTime().nullable()();` *(nullable on table so SQLite `ALTER TABLE ADD COLUMN` succeeds without non-constant default expression constraints; repository writes `DateTime.now()` on every save and falls back to `createdAt` when reading).*

**File**: `lib/data/database/tables/workout_sessions.dart`  
Preserve existing columns (`id`, `programId`, `weekId`, `dayId`, `dayName`, `startedAt`, `finishedAt`, `notes`). Add immutable snapshot columns:
- `TextColumn get programName => text().nullable()();`
- `TextColumn get weekTitle => text().nullable()();`
- `IntColumn get trackVersion => integer().nullable()();`
- `TextColumn get daySnapshotJson => text().nullable()();`

**File**: `lib/data/database/tables/marketplace_cache.dart` (new)
```dart
class MarketplaceCache extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get jsonData => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {cacheKey};
}
```

**Migration Strategy in `lib/data/database/app_database.dart`**:
- Increment `schemaVersion => 8`.
- In `onUpgrade(m, from, to)`:
  ```dart
  if (from < 8) {
    // Use defensive PRAGMA table_info checks (matching v5->v6 pattern) for each new column:
    // Programs: source_type, track_kind, is_repeating_split, is_enrolled,
    //           local_version, source_track_id, marketplace_track_id,
    //           marketplace_version, author_user_id, updated_at
    // WorkoutSessions: program_name, week_title, track_version, day_snapshot_json
    await m.createTable(marketplaceCache);
    // Backfill existing Programs rows:
    // - Set updated_at = created_at where updated_at is null
    // - Set track_kind = 'split' where id like 'split-%' or json_data like '%"category":"split"%'
    // - Set source_type = 'bundled' for known bundled IDs, else 'custom'
    // Backfill WorkoutSessions.program_name from matching Programs.name where null
  }
  ```

**`Programs` Column Merge & `ProgramModel` Hardening (`lib/data/models/program_model.dart`, `lib/data/repositories/program_repository.dart`)**:
- `ProgramRepository.getSavedTracks()` and `getSavedTrackById(id)` filter `isEnrolled == true` and merge the `Programs` Drift columns (`sourceType`, `trackKind`, `isRepeatingSplit`, `localVersion`, `sourceTrackId`, `marketplaceTrackId`, `marketplaceVersion`, `authorUserId`, `updatedAt`) onto the deserialized `ProgramModel` so upgraded v7 rows and marketplace imports never lose metadata absent from `jsonData`. Conversely, `saveProgram` persists both the Drift columns and matching JSON fields consistently.
- All 8 bundled splits (`assets/programs/split_*.json`) are 4-week progressive blocks per `tool/verify_assets.py:114` and **must** remain `isRepeatingSplit = false` during backfill and enrollment (`trackKind = 'split'`, `isRepeatingSplit = false`).
- Add optional fields on `ProgramModel` (all backward-compatible in `fromJson`/`toJson`):
  - `String? trackKind` (getter `bool get isSplit => category == 'split' || trackKind == 'split'`)
  - `bool isRepeatingSplit` (default `false`)
  - `String? sourceType` (`'bundled' | 'custom' | 'marketplace'`)
  - `int localVersion` (default `1`)
  - `String? sourceTrackId`
  - `String? marketplaceTrackId`
  - `int? marketplaceVersion`
  - `String? authorUserId`
- Harden all numeric casts in `ProgramModel`, `WeekModel`, `DayModel`, `BlockModel`, and `ExerciseModel.fromJson` using `(v as num?)?.toInt()` (including `schemaVersion`, `daysPerWeek`, `number`, `order`, `estimatedDurationSeconds`, `targetSets`, `dropsPerSet`, `restSeconds`, `repTarget`, `repScheme` list elements, `durationSeconds`, `reps`, `targetReps`, `localVersion`, `marketplaceVersion`) and validate imported marketplace payloads (non-empty `programName`, non-empty `weeks`, valid days/exercises) before saving.
- Helpers:
  - `ProgramModel copyWith({...})`
  - `ProgramModel cloneAsCustom({required String newProgramId, required String newName, bool? isRepeatingSplit})` — deep-copies weeks/days/blocks/exercises with fresh unique instance IDs (never reusing `libraryId` as `exercise.id`), sets `sourceType: 'custom'`, `localVersion: 1`, `sourceTrackId: programId`, `marketplaceTrackId: null`, `marketplaceVersion: null`, `authorUserId: null`, and updates `weeklySets` if library-backed.
  - `Map<String, WeeklySets> computeWeeklySetsFromLibrary(LibraryModel library)` — computes Week 1 direct, indirect, and effective sets per muscle group using the exact formula pinned in `tool/verify_assets.py` (`effective = direct + indirect * (muscleId == 'shoulders' ? 0.25 : 0.5)`).

#### 3.2. Single-Week Repeating Splits vs. Multi-Week Programs (`R3`)

**Cycle & Week Progression (`lib/features/program/program_providers.dart`)**:
- Guard `activeWeekIndex` (return `0` when `program.weeks.isEmpty`), `locateDay` (add nullable `locateDayOrNull(ProgramModel, String dayId)` and guard against empty `weeks`/`days` so `StateError` is never thrown), and `TrackProgressSnapshot` against empty `weeks` or `trainingDays`.
- Introduce `TrackProgressSnapshot`:
  - `int cycleNumber` (1-based; for multi-week programs, `activeWeekIndex + 1`; for repeating splits, current cycle count)
  - `int weekIndex` (always `0` for single-week repeating splits)
  - `Set<String> completedDayIds` (for multi-week: completed days in `weeks[weekIndex]`; for repeating split: completed days in the **current cycle**)
  - `NextWorkoutInfo? nextWorkout`
- **Deterministic Cycle Algorithm for `program.isRepeatingSplit == true`**:
  - If `program.weeks.isEmpty`, return cycle `1`, empty `completedDayIds`, `nextWorkout = null`.
  - Otherwise take `week = program.weeks.first`, `trainingDays = week.trainingDays`.
  - Sort `sessions` (matching `programId`) chronologically ascending by `startedAt`.
  - Iterate sessions:
    ```dart
    var cycle = 1;
    final done = <String>{};
    final trainingIds = {for (final d in trainingDays) d.id};
    for (final s in chronologicalSessions) {
      if (!trainingIds.contains(s.dayId)) continue;
      done.add(s.dayId);
      if (trainingIds.isNotEmpty && trainingIds.every(done.contains)) {
        cycle++;
        done.clear();
      }
    }
    ```
  - Result: `cycle` is the active cycle (`1, 2, 3...`), `done` are the days already completed in this cycle, and `nextWorkout` is the first day in `trainingDays` not in `done`! Once all training days in a cycle are completed, the next session automatically opens Cycle `N + 1` at `0/totalDays done`.
- **Multi-Week Programs (`!program.isRepeatingSplit`)**:
  - Preserve exact existing `activeWeekIndex` and `nextWorkoutFor` behavior (all existing unit tests in `test/features/program_progress_test.dart` and `test/features/endurance_track_test.dart` continue to pass unchanged).

#### 3.3. Custom Track Builder (`R3`)

- **Entrypoints**:
  - `Programs` empty state (`Create Custom Track`)
  - `Programs` track switcher (`+ Create` chip)
  - `Programs` active custom track edit action (`Edit track`)
  - `CatalogTrackDetailScreen` / `ProgramListScreen` (`Clone & Customize`)
- **ID Preservation & Uniqueness Invariants**:
  - When **editing** an existing track, `TrackBuilder` **preserves** existing `week.id`, `day.id`, `block.id`, and `exercise.id` on unmodified items so ongoing week/cycle completion tracking in `completedWorkoutSessionsProvider` is not wiped out.
  - When **adding or duplicating** any week, day, block, or exercise (including adding the same library exercise multiple times in one day), `TrackBuilder` **always mints a fresh unique instance ID** (never reusing `libraryId` as `exercise.id`), preventing key collisions in `DayDetailScreen._buildActiveExerciseStates` (`states[exercise.id]`) and `ActiveWorkoutState.loggedSets`.
- **Builder Capabilities (`lib/features/program/builder/`)**:
  - Track type toggle: `Repeating Split (1 week)` vs `Multi-week Program`.
  - Metadata fields: Track Name (required, 2..80 chars), Description, Setting (`Gym` / `Home` / `Both`), Level (`Beginner` / `Intermediate` / `Advanced`), Schedule note (e.g. `Mon / Wed / Fri`).
  - Weeks editor (for multi-week): add week, duplicate previous week (auto-regenerates unique day/block/exercise IDs), rename week title & focus, remove week (if > 1).
  - Days editor: add training day or rest day (`type: 'rest'`), edit day name, reorder up/down, delete day, select target muscles, optional authored duration in minutes (converted to `estimatedDurationSeconds = minutes * 60`, or `null` when left on Auto so `estimateWorkoutMinutes(day)` works seamlessly).
  - Blocks editor (inside a day editor/accordion): add block, edit block name, pick block type (`straight`, `superset`, `triSet`, `giantSet`, `dropSet`, `restPause`, `warmup`, `mobility`, `strength`, `conditioning`, `circuit`, `endurance`, `intervals`, `recovery`, `cooldown`), set `restSeconds` (`0`, `30`, `45`, `60`, `90`, `120`, `180`, or custom), edit instructions.
  - Exercise picker & custom exercise modal (`exercise_picker_sheet.dart`):
    - **From Library**: searches `libraryProvider` by name/equipment, filters by muscle group & Gym/Home, lets user preview form/steps via `showExerciseDetailSheet`, mints a new unique `exercise.id` while storing `libraryId = libraryExercise.id`, and configures `targetSets`, `repScheme` / `repTarget`, `logMode` (`time` default if `exercise.timed` else `weightReps`), and optional `instructions`.
    - **Custom Exercise**: user enters custom `name`, selects `logMode` (`weightReps`, `repsOnly`, `time`, `distance`, `cumulative`, `failure`), configures `targetSets`, `repScheme` / `repTarget` / `durationSeconds` / `distanceMeters`, optional `instructions` and `videoUrl`.
  - **Auto-Formatted `prescription`**:
    - Whenever an exercise is added or updated in Builder without a manual override, auto-format `exercise.prescription` so `CatalogTrackDetailScreen` and `ExerciseTile` never show blank prescriptions:
      - `weightReps` / `failure` / `repsOnly`: `'$targetSets × $repsLabel'` (e.g., `'3 × 10'` or `'3 × 8–12'`)
      - `time`: `targetSets == 1 ? '${seconds}s' : '$targetSets × ${seconds}s'`
      - `distance`: `targetSets == 1 ? formatDistance(meters) : '$targetSets × ${formatDistance(meters)}'`
      - `cumulative`: `'$targetSets sets / Rest Pause to $repTarget reps'`
  - **Validation Rules**:
    - Track name non-empty (2–80 chars).
    - At least 1 week; at least 1 non-rest training day across the track; every non-rest day has at least 1 block with at least 1 exercise (`targetSets >= 1`; `distanceMeters > 0` for `distance`; `durationSeconds > 0` or `repScheme` non-empty for `time`; `repTarget > 0` for `cumulative`).
  - **Saving**:
    - Persists via `ProgramRepository.saveCustomTrack(...)`, updates `selectedProgramIdProvider` to the saved track ID, invalidates `availableProgramsProvider` & `currentProgramProvider`.

#### 3.4. Workout Marketplace SQL Schema & RPCs (`R4`)

**File**: `supabase/migrations/003_workout_marketplace.sql`  
Must run cleanly after `001_friends_groups.sql` and `002_milestone_tokens.sql`.

1. **Tables**:
   - `public.marketplace_tracks`:
     - `id uuid primary key default gen_random_uuid()`
     - `author_id uuid not null references auth.users(id) on delete cascade`
     - `author_display_name text not null check (char_length(trim(author_display_name)) between 1 and 40)`
     - `title text not null check (char_length(trim(title)) between 2 and 80)`
     - `description text not null default '' check (char_length(description) <= 1000)`
     - `track_kind text not null default 'program' check (track_kind in ('program', 'split'))`
     - `is_repeating_split boolean not null default false`
     - `setting text check (setting is null or setting in ('gym', 'home', 'both'))`
     - `level text check (level is null or level in ('Beginner', 'Intermediate', 'Advanced'))`
     - `days_per_week int not null default 1 check (days_per_week between 1 and 7)`
     - `duration_weeks int not null default 1 check (duration_weeks between 1 and 52)`
     - `tags text[] not null default '{}' check (coalesce(array_length(tags, 1), 0) <= 10)`
     - `latest_version int not null default 1 check (latest_version >= 1)`
     - `import_count int not null default 0 check (import_count >= 0)`
     - `report_count int not null default 0 check (report_count >= 0)`
     - `status text not null default 'published' check (status in ('published', 'hidden', 'removed'))`
     - `created_at timestamptz not null default now()`
     - `updated_at timestamptz not null default now()`
   - `public.marketplace_track_versions`:
     - `id uuid primary key default gen_random_uuid()`
     - `track_id uuid not null references public.marketplace_tracks(id) on delete cascade`
     - `version int not null check (version >= 1)`
     - `changelog text not null default '' check (char_length(changelog) <= 500)`
     - `payload_json jsonb not null check (jsonb_typeof(payload_json) = 'object' and payload_json ? 'weeks' and octet_length(payload_json::text) <= 262144)`
     - `exercise_count int not null default 0 check (exercise_count >= 0)`
     - `created_at timestamptz not null default now()`
     - `unique (track_id, version)`
   - `public.marketplace_track_imports`:
     - `track_id uuid not null references public.marketplace_tracks(id) on delete cascade`
     - `user_id uuid not null references auth.users(id) on delete cascade`
     - `imported_version int not null check (imported_version >= 1)`
     - `imported_at timestamptz not null default now()`
     - `primary key (track_id, user_id)`
   - `public.marketplace_track_reports`:
     - `id uuid primary key default gen_random_uuid()`
     - `track_id uuid not null references public.marketplace_tracks(id) on delete cascade`
     - `reporter_id uuid not null references auth.users(id) on delete cascade`
     - `reason text not null check (reason in ('spam', 'unsafe_training', 'offensive', 'broken_plan', 'copyright', 'other'))`
     - `details text not null default '' check (char_length(details) <= 500)`
     - `status text not null default 'open' check (status in ('open', 'reviewed', 'dismissed', 'actioned'))`
     - `created_at timestamptz not null default now()`
     - `unique (track_id, reporter_id)`
2. **Indexes**:
   - `idx_marketplace_tracks_discover on public.marketplace_tracks (status, import_count desc, updated_at desc)`
   - `idx_marketplace_tracks_filter on public.marketplace_tracks (status, track_kind, setting, days_per_week)`
   - `idx_marketplace_tracks_author on public.marketplace_tracks (author_id, updated_at desc)`
   - `idx_marketplace_tracks_tags on public.marketplace_tracks using gin (tags)`
   - `idx_marketplace_track_versions_track_ver on public.marketplace_track_versions (track_id, version desc)`
   - `idx_marketplace_track_reports_track on public.marketplace_track_reports (track_id, status)`
3. **RLS Policies & Explicit Grants**:
   - Enable RLS on all 4 tables.
   - Explicit read grants for public catalog browsing: `grant select on public.marketplace_tracks, public.marketplace_track_versions to anon, authenticated;`.
   - `marketplace_tracks`: `SELECT` allowed for `status = 'published' or author_id = auth.uid()` (so discovery works for anon/authenticated, authors see own hidden tracks). No direct `INSERT`/`UPDATE` policies (all mutations go through validated `SECURITY DEFINER` RPCs so `import_count`, `report_count`, `latest_version`, and `status` cannot be forged by clients). `DELETE` allowed only for `author_id = auth.uid()`.
   - `marketplace_track_versions`: `SELECT` allowed when parent track is `'published'` or `author_id = auth.uid()`. No direct writes.
   - `marketplace_track_imports`: `SELECT` allowed for `user_id = auth.uid()`. No direct writes.
   - `marketplace_track_reports`: `SELECT` allowed for `reporter_id = auth.uid()`. No direct writes.
4. **RPC Functions (`SECURITY DEFINER`, `set search_path = public`)**:
   - All 5 RPCs include explicit `revoke all on function ... from public; grant execute on function ... to authenticated;` (matching `002_milestone_tokens.sql`).
   - `publish_marketplace_track(p_author_display_name, p_title, p_description, p_track_kind, p_is_repeating_split, p_setting, p_level, p_days_per_week, p_duration_weeks, p_tags, p_payload_json, p_exercise_count, p_changelog)` -> requires `auth.uid() is not null`, inserts `marketplace_tracks` + version `1` atomically, returns `marketplace_tracks` row.
   - `publish_track_version(p_track_id, p_title, p_description, p_track_kind, p_is_repeating_split, p_setting, p_level, p_days_per_week, p_duration_weeks, p_tags, p_payload_json, p_exercise_count, p_changelog)` -> verifies `author_id = auth.uid()` **and `status = 'published'`** (rejects hidden/removed tracks so moderation cannot be bypassed), increments `latest_version = latest_version + 1`, inserts immutable row in `marketplace_track_versions`, updates metadata + `updated_at`.
   - `record_track_import(p_track_id, p_version)` -> verifies track exists with **`status = 'published'`**, upserts `(track_id, auth.uid())` into `marketplace_track_imports`; increments `import_count` **only on first import by that user** (prevents count inflation).
   - `report_marketplace_track(p_track_id, p_reason, p_details)` -> verifies track exists with **`status = 'published'`**, prevents reporting own track (`author_id = auth.uid()`), inserts `(track_id, auth.uid())` with `on conflict do nothing`; if inserted, increments `report_count`, and auto-sets `status = 'hidden'` once `report_count >= 5`.
   - `unpublish_marketplace_track(p_track_id)` -> verifies `author_id = auth.uid()`, sets `status = 'removed'`.
5. **Client Wiring, Query Escaping & Ownership Rules**:
   - `SupabaseMarketplaceService` in `lib/main.dart` reuses `SupabaseBootstrap.ensureInitialized`, `() => SupabaseBootstrap.clientOrNull`, and `CrewConfig.isConfigured` (never calling `Supabase.initialize` separately).
   - `MarketplaceService.listTracks(...)` supports `limit` & `offset` pagination; `SupabaseMarketplaceService` escapes PostgREST filter metacharacters (`,`, `(`, `)`, `%`, `_`, `\`) before constructing `.or(...)` `ilike` filters.
   - Publishing is restricted to tracks with `sourceType == 'custom'` (and `authorUserId == currentUserId` for version updates). Upon successful publish, `MarketplaceRepository` persists `marketplaceTrackId`, `marketplaceVersion`, and `authorUserId` back onto the local `Programs` row in SQLite.
   - `CatalogTrackDetailScreen` enforces the `activeWorkoutSessionProvider?.programId == trackId` guard on `"Update to vN"` and `"Remove"`.

---

## B. Limitations, Edge Cases & Design Decisions (R1)

1. **Track Versioning vs. In-Progress & Historical Workouts**:
   - *Limitation*: A user might start a workout on v1 of a track, edit the track to v2 later, or delete a custom track completely; similarly, a Marketplace author might publish v2 of a track after users imported v1.
   - *Decision*:
     - **History**: `WorkoutSessions` snapshots `programName`, `weekTitle`, `trackVersion`, and `daySnapshotJson` at session start, and `ExerciseLogs` already snapshots `exerciseName`, `blockType`, `logMode`, and `targetReps`. Editing or deleting a track never alters past sessions.
     - **Active Session Guard**: While `activeWorkoutSessionProvider != null`, the UI blocks editing or deleting the currently running `programId` (and blocks switching tracks, matching existing behavior) with a clear snackbar message.
     - **Marketplace Updates**: Importing a Marketplace track stores `marketplaceTrackId` and `marketplaceVersion` locally. If the Marketplace has a newer `latestVersion`, `CatalogTrackDetailScreen` offers `"Update to vN"` (which updates the local track only on explicit user action, leaving past `WorkoutSessions` intact).
2. **Empty States Across All Screens**:
   - *Limitation*: Existing code assumed `currentProgramProvider` and `nextWorkoutDayProvider` always resolved to a non-null track (`ffts-4week`).
   - *Decision*:
     - `HomeScreen`: Shows `"No track selected"` + coral `"Choose a track"` (`/catalog`) + create button (`/track-builder`), while keeping KPIs, Quote, Crew card, and Milestone Vault functional (all work with 0 sessions/0 tracks).
     - `ProgramListScreen`: Shows `EmptyState` with coral `"Browse Workouts & Splits"` (`/catalog`) and secondary `"Create Custom Track"` (`/track-builder`).
     - `ProgressScreen` & `HistoryScreen`: Already render clean empty states when `logs`/`sessions` are empty and direct users to `/programs` (which now cleanly presents the empty-state picker).
     - `HomeWidgetService` & `FluxWidgetService`: Already handle `trainingDays = {}` and `nextWorkoutName = null` (`"No workout planned"` / `"Open app"` / `"fitnesstracker:///"`).
     - `Crew`: Solo/no-track users are unaffected; completed sessions on any custom/imported track use `session.programName` snapshot so Crew feed cards always show the track name.
3. **Offline-First & Unauthenticated / Unconfigured Supabase Behavior**:
   - *Limitation*: App must work offline on cold starts and in builds without `SUPABASE_URL`/`SUPABASE_ANON_KEY`.
   - *Decision*:
     - Prebuilt Programs (4) and Prebuilt Splits (8) are bundled JSON assets and work 100% offline with zero auth.
     - Custom Track Builder & local persistence are 100% offline.
     - Community Marketplace reads cache latest results in Drift `MarketplaceCache` for offline viewing; when offline or unconfigured (`!CrewConfig.isConfigured`), `CatalogScreen` displays cached tracks (if any) plus a calm status banner without crashing.
     - Community browsing uses public RLS (`status = 'published'`); mutations (publish, update, import telemetry, report) use anonymous Supabase auth via `ensureSignedIn()`, matching `SupabaseCrewService`. If offline during a local import from cached Marketplace data, local enrollment succeeds and `recordImport` fails silently/best-effort without blocking the user.
4. **Discovery, Search & Filtering**:
   - *Limitation*: Marketplace queries should support filtering without requiring external search infrastructure (Algolia/Typesense) or online connectivity for prebuilt tracks.
   - *Decision*:
     - Unified `CatalogScreen` has two segments: `Prebuilt` (the 4 programs + 8 splits moved from Explore) and `Community` (published marketplace tracks).
     - Both support search by title/description/tags, filter by kind (`All`, `Programs`, `Splits`), setting (`All`, `Gym`, `Home`), `daysPerWeek` (`Any`, `3`, `4`, `5`, `6`), `level`, and sort (`Popular`, `Newest`).
     - Prebuilt filtering runs instantaneously in-memory; Community filtering uses indexed PostgREST queries + local query fallback on cached pages.
5. **Moderation, Reporting & Abuse Prevention**:
   - *Limitation*: Community-published tracks could contain spam, broken/empty plans, copyright violations, or unsafe prescriptions, and there is no dedicated admin dashboard in this app.
   - *Decision*:
     - Server-side SQL constraints enforce payload structure (`jsonb_typeof = 'object'`, `? 'weeks'`), string length bounds, valid enums, and unique `(track_id, reporter_id)` per report.
     - Authors cannot report their own tracks; `report_marketplace_track` atomically increments `report_count` and automatically transitions `status = 'hidden'` at `>= 5` unique reports.
     - Client also stores locally hidden/reported `trackId`s in `SharedPreferences` (`marketplace_reported_track_ids`) so a reported track disappears immediately from the reporter's feed.
     - Validation before publishing ensures at least 1 training day, at least 1 exercise, valid `logMode`s, and payload JSON size cap (`<= 256 KB`).
6. **Single-Week Repeating Splits vs. Multi-Week Programs**:
   - *Limitation*: Existing `activeWeekIndex` / `nextWorkoutFor` checked all-time `sessions` against `week.id`, which would permanently mark a 1-week repeating split `100% done` after one pass.
   - *Decision*: Explicit `isRepeatingSplit` flag drives cycle-based reset (`Cycle 1`, `Cycle 2`, ...) whenever all `trainingDays` in the week are completed once, while multi-week programs preserve week-by-week progression.
7. **Legacy Upgrade Reconciliation & Backup Restore**:
   - *Limitation*: Existing users who never switched away from `ffts-4week` had no `selected_program_id` key in `SharedPreferences`; conversely, a fresh user who creates a track, logs a workout, and later deletes their last track must NOT be auto-re-enrolled on next launch. Also, restoring a `schemaVersion <= 7` backup overwrites SQLite & `SharedPreferences` mid-run.
   - *Decision*: `reconcileLegacyInstallIfNeeded` is gated by a one-time `SharedPreferences` boolean sentinel (`legacy_program_reconciliation_done_v1`). On first check when the sentinel is unset, if `db.programs` has rows or `db.workoutSessions` references a known bundled ID (`bundledProgramAssets` / `bundledSplitAssets`), it restores `selected_program_id` (hydrating only matching bundled assets, never falling back to `defaultProgramId` for deleted/unknown custom IDs), then sets `legacy_program_reconciliation_done_v1 = true`. After `BackupRepository.restoreBackup` succeeds, `RestoreGateScreen` invalidates `databaseProvider` and program/analytics providers and re-runs reconciliation.

---

## C. Incremental Implementation Plan (Milestones & Disjoint File Ownership)

> **Execution Order**: Execute M1 -> M2 -> M3 -> M4 -> M5 sequentially. Destinations (`/catalog`, `/track-builder`) are built and routed in M3 **before** M4 switches `app.dart`/`HomeScreen`/`ProgramListScreen` and removes Explore Splits, so every milestone compiles and keeps the app & tests runnable without broken routes or unreachable splits.

### Milestone 1: Drift v8 Migration, ProgramModel Extensions, Repository Refactor & Backup Invalidation
- **Owned Files (Modify / Create)**:
  - `lib/data/database/tables/programs.dart` *(modify)*
  - `lib/data/database/tables/workout_sessions.dart` *(modify)*
  - `lib/data/database/tables/marketplace_cache.dart` *(create)*
  - `lib/data/database/app_database.dart` *(modify — `schemaVersion => 8`, `onUpgrade` `from < 8`, `clearUserData`)*
  - `lib/data/database/app_database.g.dart` *(regenerate via `build_runner`)*
  - `lib/data/models/program_model.dart` *(modify — track metadata, `isRepeatingSplit`, `(v as num?)?.toInt()` cast hardening, `copyWith`, `cloneAsCustom`, `computeWeeklySetsFromLibrary`)*
  - `lib/data/repositories/program_repository.dart` *(modify — catalog vs enrolled separation, column-to-model merge, no forced fallback, custom/marketplace CRUD, delete, sentinel-gated `reconcileLegacyInstallIfNeeded`)*
  - `lib/data/repositories/workout_repository.dart` *(modify — `startSession` snapshot params, `getSessionById`)*
  - `lib/features/onboarding/restore_gate_screen.dart` *(modify — invalidate `databaseProvider` & program/analytics providers after `restoreBackup`)*
  - `test/features/crew_challenger_regression_test.dart` *(modify — update line 517 `PRAGMA user_version` assertion from `6` to `8` / `upgraded.schemaVersion`)*
  - `test/data/database_migration_v8_test.dart` *(create)*
  - `test/data/program_model_test.dart` *(modify/extend)*
  - `test/data/repositories/program_repository_test.dart` *(modify/update)*
- **Note**: Leave `lib/app.dart`, `lib/features/program/program_providers.dart` default selection, and `ExploreScreen` untouched during M1 so existing UI & widget tests remain green.
- **Verification**:
  - `build_runner` generates clean `app_database.g.dart`.
  - `flutter test test/data/ test/features/crew_challenger_regression_test.dart` passes (migration v7 -> v8 preserves sessions/logs/programs/tokens, zero auto-enrollment on fresh DB, sentinel prevents re-enrollment after deleting last track, clone/CRUD/delete work without losing sessions).

### Milestone 2: Workout Marketplace SQL Migration, Models, Service & Repository
- **Owned Files (Create / Modify)**:
  - `supabase/migrations/003_workout_marketplace.sql` *(create — tables, size/tag checks, GIN index, `anon`/`authenticated` grants, RLS, 5 `SECURITY DEFINER` RPCs with `status = 'published'` checks)*
  - `lib/data/models/marketplace_model.dart` *(create)*
  - `lib/services/marketplace_service.dart` *(create — `MarketplaceService`, `SupabaseMarketplaceService` with PostgREST filter escaping & `limit`/`offset` pagination, `UnconfiguredMarketplaceService`, `InMemoryMarketplaceService`, `friendlyMarketplaceError`)*
  - `lib/data/repositories/marketplace_repository.dart` *(create — offline cache via `MarketplaceCache`, unified Prebuilt + Community catalog, payload validation on import, publish with local metadata writeback, version update, report)*
  - `lib/main.dart` *(modify — add `marketplaceServiceProvider` via `SupabaseBootstrap` + `CrewConfig.isConfigured` and `marketplaceRepositoryProvider`)*
  - `test/data/marketplace_model_test.dart` *(create)*
  - `test/services/marketplace_service_test.dart` *(create)*
- **Verification**:
  - `InMemoryMarketplaceService` + `MarketplaceRepository` tests verify publish (custom-only), version bump (published-only), discovery pagination & filtering, PostgREST query escaping, idempotent import counts, report deduplication + auto-hide moderation, offline cache fallback, and unconfigured/unauthenticated behavior without live Supabase.

### Milestone 3: Custom Track Builder & Catalog/Marketplace UI + Routes
- **Owned Files (Create / Modify)**:
  - `lib/features/program/builder/track_builder_state.dart` *(create — draft models, ID preservation on edit vs fresh unique instance IDs on add/duplicate, auto-formatted `prescription`, `estimatedDurationSeconds = minutes * 60`, validation, `ProgramModel` conversion, weekly set recomputation)*
  - `lib/features/program/builder/exercise_picker_sheet.dart` *(create — Exercise Library search/filter + custom exercise form)*
  - `lib/features/program/builder/track_builder_screen.dart` *(create — create, edit, and clone/remix UI for repeating splits & multi-week programs)*
  - `lib/features/catalog/catalog_providers.dart` *(create)*
  - `lib/features/catalog/catalog_screen.dart` *(create — unified Prebuilt Programs & Splits + Community Marketplace with search/filters/pagination/offline/unconfigured states)*
  - `lib/features/catalog/catalog_track_detail_screen.dart` *(create — detail view for Prebuilt Programs, Prebuilt Splits [with `WeeklySetsCard`], and Community tracks [with version badge, import, clone, update, report, and active-workout guard])*
  - `lib/features/catalog/publish_track_sheet.dart` *(create — publish / publish new version modal for custom tracks)*
  - `lib/router.dart` *(modify — add `/catalog`, `/catalog/:source/:trackId`, `/track-builder`, `/track-builder/:programId` root-navigator routes while keeping existing routes working)*
  - `test/features/program/track_builder_test.dart` *(create)*
  - `test/features/catalog/catalog_screen_test.dart` *(create)*
- **Verification**:
  - Widget & unit tests verify creating a single-week repeating split and a multi-week program, ID preservation on edit vs uniqueness on duplicate/library reuse, auto-formatted `prescription` and `estimatedDurationSeconds`, running/logging a workout from a custom track, and browsing/importing/publishing/updating/reporting in Catalog/Marketplace UI.

### Milestone 4: Optional Track Enrollment, Empty States, History Snapshots & Explore Splits Removal
- **Owned Files (Modify / Delete)**:
  - `lib/app.dart` *(modify — nullable `selectedProgramId`, remove `defaultProgramId` fallback)*
  - `lib/features/program/program_providers.dart` *(modify — nullable `selectedProgramIdProvider`/`currentProgramProvider`, keep `availableProgramsProvider` canonical, add `programByIdProvider`, cycle-aware `TrackProgressSnapshot`, guarded `activeWeekIndex`/`locateDay`, legacy reconciliation trigger)*
  - `lib/features/program/program_list_screen.dart` *(modify — empty state gated on `currentProgramProvider` == `null` omitting `EmptyState.actionLabel` + 1 coral `AccentButton` + 1 `OutlinedButton`, remove `programs.length < 2` hide guard in `_TrackSwitcher`, add `+ Browse`/`+ Create`/manage actions, cycle header)*
  - `lib/features/program/day_detail_screen.dart` *(modify — watch `programByIdProvider(widget.programId)`, pass snapshot metadata to `initDay`, handle null/empty program cleanly)*
  - `lib/features/workout/providers/active_workout_provider.dart` *(modify — pass `programName`, `weekTitle`, `trackVersion`, `daySnapshotJson` to `startSession`; use `session.programName` fallback in `_enqueueCrewActivity`)*
  - `lib/features/home/home_screen.dart` *(modify — `_TodayCard` empty state gated on `currentProgramProvider` == `null` and no active workout, 1 coral `AccentButton` budget)*
  - `lib/features/history/history_screen.dart` & `lib/features/history/session_detail_screen.dart` *(modify — display `session.programName` snapshot when available)*
  - `lib/features/explore/explore_screen.dart` *(modify — remove Splits tab & `SlidingSegmentedControl`, render `MuscleLibraryView` directly)*
  - `lib/features/explore/explore_providers.dart` *(modify — remove `exploreSplitsProvider`)*
  - `lib/features/explore/splits_view.dart` & `lib/features/explore/split_detail_screen.dart` *(delete from Explore)*
  - `lib/router.dart` *(modify — remove `/explore` `startOnSplits` and `/explore/split/:programId`)*
  - `test/core/app_test.dart`, `test/features/program_progress_test.dart`, `test/features/explore_test.dart`, `test/features/split_session_test.dart`, `test/features/home_screen_test.dart`, `test/features/program_tracks_test.dart` *(update & extend for zero pre-enrolled tracks, Explore without Splits, Catalog split session end-to-end, cycle progression, and empty states)*
- **Verification**:
  - Fresh `AppDatabase` + empty `SharedPreferences` renders `HomeScreen` and `ProgramListScreen` with 0 pre-enrolled tracks and no errors.
  - `ExploreScreen` renders Muscle Library only without `Splits` tab; `split_session_test.dart` runs end-to-end via `/catalog`.
  - Editing/deleting a track preserves `WorkoutSessions` in `HistoryScreen` & `SessionDetailScreen`.

### Milestone 5: Design Rules, Visual Render Smoke & Final Verification Gate
- **Owned Files (Modify)**:
  - `design/DESIGN.md` *(modify §9 adoption table only — remove Splits from Explore row, add empty Home/Programs states, Catalog [0 coral], CatalogTrackDetail [<=1 coral], TrackBuilder [1 coral]; keep §2 coral hex tokens untouched so `verify_assets.py` D3 passes)*
  - `test/core/design_rules_test.dart` *(modify — cover empty Home/Programs, Explore without Splits, Catalog, CatalogTrackDetail, TrackBuilder)*
  - `tool/screens/render_screens_test.dart` *(modify — update Explore/Catalog navigation)*
- **Verification**:
  - `python3 tool/verify_assets.py` -> 0 failures
  - `flutter analyze --no-pub` -> 0 errors, 0 new warnings (only 1 pre-existing warning in `milestone_vault_screen_test.dart:26`)
  - `flutter test` -> 0 regressions on all baseline-passing tests, `crew_challenger_regression_test.dart` passing at v8, and 100% pass on all new/updated tests (noting the 4 pre-existing uncommitted Milestone-Tokens failures: `active_workout_provider_test.dart:171` and `milestone_vault_screen_test.dart:161, 251, 363`).

---

## D. Verification & Acceptance Matrix

| Acceptance Criterion | Verification Method & Concrete Tests |
|---|---|
| Research, limitations, compatibility, and pre-implementation plan produced before code changes | This document (`docs/CUSTOM_TRACKS_AND_MARKETPLACE_PLAN.md`) covering R1–R4, limitations, cross-feature matrix, Drift v8 & Supabase `003` schemas, and M1–M5 plan. |
| Fresh/new users start with zero pre-enrolled tracks and can select any prebuilt track or create custom without errors or forced default fallback | `test/core/app_test.dart`, `test/data/repositories/program_repository_test.dart`, `test/features/program_tracks_test.dart`, `test/features/home_screen_test.dart` |
| Prebuilt splits moved from Explore to Prebuilt Workouts / Marketplace catalog; Explore continues functioning cleanly | `test/features/explore_test.dart` (asserts Splits absent, Muscle Library & sheet intact), `test/features/catalog/catalog_screen_test.dart`, `test/features/split_session_test.dart`, `python3 tool/verify_assets.py` |
| Existing users' enrolled/saved tracks and logged workout history remain intact and readable after upgrading | `test/data/database_migration_v8_test.dart` (v7->v8 upgrade with existing `Programs`, `WorkoutSessions`, `ExerciseLogs`, `MilestoneTokens`, and sentinel-gated `legacy_program_reconciliation_done_v1`), `test/features/crew_challenger_regression_test.dart` (v4->v8 upgrade) |
| Users can create, edit, clone/remix, and save single-week repeating splits & multi-week custom tracks using the exercise library, and run/log workouts | `test/features/program/track_builder_test.dart`, `test/features/program_progress_test.dart` (cycle progression + immutable session snapshots after edit/delete) |
| Versioned Supabase SQL migration defines marketplace tables, access rules, versioning, and reporting/moderation without conflicting with `001`/`002` | `supabase/migrations/003_workout_marketplace.sql` reviewed against `001_friends_groups.sql` & `002_milestone_tokens.sql` |
| Client repository and UI flows allow publishing, discovering, and importing marketplace tracks into local saved tracks without requiring live remote deployment | `test/services/marketplace_service_test.dart`, `test/features/catalog/catalog_screen_test.dart` |
| `flutter analyze` passes with zero errors; `flutter test` passes with zero failures (accounting for documented pre-edit baseline) | `flutter analyze --no-pub` (0 errors, 0 new warnings; 1 pre-existing warning in `milestone_vault_screen_test.dart:26`), `flutter test` (0 regressions on all 302+ baseline tests + `crew_challenger_regression_test.dart` fixed + 100% pass on all new/updated tests; 4 pre-existing uncommitted Milestone-Tokens failures), `test/core/design_rules_test.dart`, `python3 tool/verify_assets.py` |
