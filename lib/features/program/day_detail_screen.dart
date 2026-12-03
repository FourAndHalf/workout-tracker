import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/elapsed_time.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/ledger.dart';
import '../../data/models/program_model.dart';
import '../../services/daily_workout_alarm_service.dart';
import '../../core/utils/workout_estimate.dart';
import '../../main.dart';
import '../workout/providers/active_workout_provider.dart';
import '../workout/widgets/rest_timer_widget.dart';
import 'program_providers.dart';
import 'widgets/block_card.dart';
import 'widgets/exercise_tile.dart';
import '../../core/widgets/accent.dart';

class DayDetailScreen extends ConsumerStatefulWidget {
  final String programId;
  final String dayId;

  const DayDetailScreen({
    super.key,
    required this.programId,
    required this.dayId,
  });

  @override
  ConsumerState<DayDetailScreen> createState() => _DayDetailScreenState();
}

class _DayDetailScreenState extends ConsumerState<DayDetailScreen>
    with WidgetsBindingObserver {
  static const _fallbackTargetSeconds = 45 * 60;
  Timer? _elapsedTimer;
  bool _wasActive = false;
  String? _lastLockScreenState;
  late final DailyWorkoutAlarmService _alarmService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _alarmService = ref.read(dailyWorkoutAlarmServiceProvider);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  void _syncActiveTracking(bool isActive) {
    if (isActive == _wasActive) return;
    _wasActive = isActive;

    if (isActive) {
      _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (mounted) setState(() {});
      });
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        unawaited(WakelockPlus.enable().catchError((_) {}));
      }
    } else {
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
      _lastLockScreenState = null;
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        unawaited(WakelockPlus.disable().catchError((_) {}));
      }
      _alarmService.setActiveWorkoutActionHandler(null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _elapsedTimer?.cancel();
    if (_wasActive) {
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        unawaited(WakelockPlus.disable().catchError((_) {}));
      }
      _alarmService.setActiveWorkoutActionHandler(null);
    }
    super.dispose();
  }

  String _formatElapsed(int seconds) {
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _lockScreenSetLabel(ActiveWorkoutState state, DayModel day) {
    if (day.blocks.isEmpty) return 'Workout complete';
    final block =
        day.blocks[state.currentBlockIndex.clamp(0, day.blocks.length - 1)];
    if (block.exercises.isEmpty) return 'Workout complete';
    final exercise =
        block.exercises[state.currentExerciseIndex.clamp(
          0,
          block.exercises.length - 1,
        )];
    final logged = state.loggedSets[exercise.id]?.length ?? 0;
    final set = (logged + 1).clamp(1, exercise.targetSets);
    return '${exercise.name}  •  Set $set/${exercise.targetSets}';
  }

  String _nextExerciseName(ActiveWorkoutState state, DayModel day) {
    for (
      var blockIndex = state.currentBlockIndex;
      blockIndex < day.blocks.length;
      blockIndex++
    ) {
      final block = day.blocks[blockIndex];
      final start = blockIndex == state.currentBlockIndex
          ? state.currentExerciseIndex + 1
          : 0;
      if (start < block.exercises.length) return block.exercises[start].name;
    }
    return 'Workout complete';
  }

  int _targetSeconds(DayModel day) {
    final estimated = estimateWorkoutMinutes(day) * 60;
    return estimated > 0 ? estimated : _fallbackTargetSeconds;
  }

  void _syncLockScreenNotification(ActiveWorkoutState state, DayModel day) {
    if (state.sessionId == null || state.startTime == null) return;
    final currentSet = _lockScreenSetLabel(state, day);
    final nextExercise = _nextExerciseName(state, day);
    final key =
        '${state.currentBlockIndex}:${state.currentExerciseIndex}:$currentSet:$nextExercise:${state.startTime!.millisecondsSinceEpoch}';
    if (_lastLockScreenState == key) return;
    _lastLockScreenState = key;
    _alarmService.setActiveWorkoutActionHandler(() async {
      await ref
          .read(activeWorkoutProvider(widget.dayId).notifier)
          .completeCurrentSetFromLockScreen();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _alarmService.updateWorkoutTimer(
        state.startTime!,
        workoutName: day.name,
        targetEndAt: state.startTime!.add(
          Duration(seconds: _targetSeconds(day)),
        ),
        currentSet: currentSet,
        nextExercise: nextExercise,
      );
    });
  }

  Map<String, ActiveExerciseLogState> _buildActiveExerciseStates(
    ActiveWorkoutState workoutState,
    ActiveWorkoutNotifier notifier,
    DayModel day,
  ) {
    final states = <String, ActiveExerciseLogState>{};
    for (final block in day.blocks) {
      for (final exercise in block.exercises) {
        final loggedSets = workoutState.loggedSets[exercise.id] ?? [];
        final chunks = workoutState.restPauseChunks[exercise.id] ?? [];
        states[exercise.id] = ActiveExerciseLogState(
          currentSetNumber: loggedSets.length + 1,
          loggedSets: loggedSets,
          restPauseChunks: chunks,
          isPaused: workoutState.isPaused,
          onLogSet:
              ({
                weight,
                reps,
                hitFailure = false,
                durationSeconds,
                distanceMeters,
              }) {
                notifier.logSet(
                  exercise: exercise,
                  block: block,
                  weight: weight,
                  reps: reps,
                  hitFailure: hitFailure,
                  durationSeconds: durationSeconds,
                  distanceMeters: distanceMeters,
                );
              },
          onAddChunk: (chunkReps) {
            notifier.addRestPauseChunk(
              exercise: exercise,
              block: block,
              chunkReps: chunkReps,
            );
          },
        );
      }
    }
    return states;
  }

  @override
  Widget build(BuildContext context) {
    final programAsync = ref.watch(programByIdProvider(widget.programId));
    final workoutState = ref.watch(activeWorkoutProvider(widget.dayId));
    final workoutNotifier = ref.read(
      activeWorkoutProvider(widget.dayId).notifier,
    );
    final isActive = workoutState.sessionId != null;
    _syncActiveTracking(isActive);

    final loadedProgram = programAsync.value;
    final dayWeek = loadedProgram == null ? null : _findDay(loadedProgram);

    return Scaffold(
      appBar: AppBar(
        title: loadedProgram == null || dayWeek == null
            ? null
            : Text(
                loadedProgram.isRepeatingSplit
                    ? 'Cycle · Day ${dayWeek.$2.order}'
                    : 'Week ${dayWeek.$1.number} · Day ${dayWeek.$2.order}',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.colors.textSecondary),
              ),
      ),
      body: programAsync.when(
        data: (program) {
          if (program == null) {
            return EmptyState(
              icon: LucideIcons600.calendarX,
              message: 'Track not found',
              subtitle: 'This workout track is no longer saved.',
              actionLabel: 'Go back',
              onAction: () => Navigator.of(context).maybePop(),
            );
          }
          final located = _findDay(program);
          if (located == null) {
            return EmptyState(
              icon: LucideIcons600.calendarX,
              message: 'Workout day not found',
              subtitle: 'This workout day is no longer in the track.',
              actionLabel: 'Go back',
              onAction: () => Navigator.of(context).maybePop(),
            );
          }
          final (week, day) = located;

          if (isActive) {
            _syncLockScreenNotification(workoutState, day);
          }

          final elapsedSeconds = workoutState.startTime == null || !isActive
              ? 0
              : elapsedSecondsSince(
                  workoutState.startTime!,
                  now: workoutState.pausedAt,
                );

          final activeExerciseStates = isActive
              ? _buildActiveExerciseStates(workoutState, workoutNotifier, day)
              : null;

          final targetSeconds = _targetSeconds(day);
          final (setsDone, setsTotal) = _setProgress(workoutState, day);

          return Column(
            children: [
              if (isActive)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: _SessionPanel(
                    elapsed: _formatElapsed(elapsedSeconds),
                    target: _formatElapsed(targetSeconds),
                    isPaused: workoutState.isPaused,
                    setsDone: setsDone,
                    setsTotal: setsTotal,
                    nowLabel: _lockScreenSetLabel(workoutState, day),
                    onTogglePause: workoutState.isPaused
                        ? workoutNotifier.resume
                        : workoutNotifier.pause,
                  ),
                ),
              Expanded(
                // Not a lazy ListView: exercise tiles hold their typed
                // weight/reps, which must survive scrolling out of view.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        day.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        week.title,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: context.colors.textSecondary),
                      ),
                      if (week.focus != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          week.focus!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: context.colors.textMuted),
                        ),
                      ],
                      const SizedBox(height: 16),

                      if (!isActive && !day.isRestDay) ...[
                        _OverviewStrip(day: day),
                        const SizedBox(height: 12),
                      ],

                      if (day.instructions != null) ...[
                        Text(
                          day.instructions!,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: context.colors.textSecondary),
                        ),
                        const SizedBox(height: 12),
                      ],

                      if (day.isRestDay)
                        const EmptyState(
                          icon: LucideIcons600.moon,
                          message: 'Rest day',
                          subtitle:
                              'Nothing to log. Recovery is part of the plan.',
                        ),

                      if (day.reviewNote != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: context.colors.warningContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                LucideIcons600.triangleAlert,
                                color: context.colors.warning,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  day.reviewNote!,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: context.colors.warning),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      IgnorePointer(
                        ignoring: workoutState.isPaused,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          opacity: workoutState.isPaused ? 0.45 : 1,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final entry in day.blocks.asMap().entries)
                                BlockCard(
                                  block: entry.value,
                                  blockIndex: entry.key,
                                  activeExerciseStates: activeExerciseStates,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              if (isActive && workoutState.isResting)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: RestTimerWidget(
                    initialSeconds: workoutState.restSeconds,
                    paused: workoutState.isPaused,
                    onComplete: () => workoutNotifier.dismissRestTimer(),
                    onDismiss: () => workoutNotifier.dismissRestTimer(),
                  ),
                ),

              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(
                  color: context.colors.card,
                  border: Border(top: BorderSide(color: context.colors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    width: double.infinity,
                    child: day.isRestDay && !isActive
                        ? const SizedBox.shrink()
                        : isActive
                        ? AccentButton(
                            icon: LucideIcons600.flag,
                            label: 'Finish workout',
                            onPressed: () async {
                              await _alarmService.stopWorkoutTimer();
                              await workoutNotifier.finishWorkout();
                              ref.invalidate(completedWorkoutSessionsProvider);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Workout saved. Nice work.'),
                                  ),
                                );
                              }
                            },
                          )
                        : AccentButton(
                            icon: LucideIcons600.play,
                            label: 'Start ${day.name} Workout',
                            onPressed: () {
                              workoutNotifier.initDay(
                                day,
                                weekId: week.id,
                                programId: widget.programId,
                                programName: program.programName,
                                weekTitle: week.title,
                                trackVersion: program.localVersion,
                                daySnapshotJson: jsonEncode(day.toJson()),
                              );
                            },
                          ),
                  ),
                ),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) =>
            Center(child: Text('Error loading day detail: $err')),
      ),
    );
  }

  (WeekModel, DayModel)? _findDay(ProgramModel program) =>
      locateDayOrNull(program, widget.dayId);

  /// Sets logged against sets planned; a rest-pause target counts as one.
  (int, int) _setProgress(ActiveWorkoutState state, DayModel day) {
    var done = 0;
    var total = 0;
    for (final block in day.blocks) {
      for (final exercise in block.exercises) {
        if (exercise.logMode == 'cumulative') {
          total++;
          final reps = (state.restPauseChunks[exercise.id] ?? const <int>[])
              .fold(0, (sum, v) => sum + v);
          if (reps >= (exercise.repTarget ?? 100)) done++;
        } else {
          total += exercise.targetSets;
          done += (state.loggedSets[exercise.id]?.length ?? 0).clamp(
            0,
            exercise.targetSets,
          );
        }
      }
    }
    return (done, total);
  }
}

/// Pinned above the plan while a workout runs: the clock, pause, and how far
/// through the day's sets the user is.
class _SessionPanel extends StatelessWidget {
  final String elapsed;
  final String target;
  final bool isPaused;
  final int setsDone;
  final int setsTotal;
  final String nowLabel;
  final VoidCallback onTogglePause;

  const _SessionPanel({
    required this.elapsed,
    required this.target,
    required this.isPaused,
    required this.setsDone,
    required this.setsTotal,
    required this.nowLabel,
    required this.onTogglePause,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall?.copyWith(color: colors.textSecondary);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(isPaused ? 'Paused' : 'Elapsed', style: muted),
                        const SizedBox(width: 8),
                        if (isPaused)
                          StatusBadge(
                            'On hold',
                            foreground: colors.warning,
                            background: colors.warningContainer,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      elapsed,
                      style: AppText.metricHero.copyWith(
                        color: isPaused ? colors.textSecondary : null,
                      ),
                    ),
                    Text('Target $target', style: muted),
                  ],
                ),
              ),
              RoundIconButton(
                tooltip: isPaused ? 'Resume workout' : 'Pause workout',
                icon: isPaused ? LucideIcons600.play : LucideIcons600.pause,
                filled: isPaused,
                onPressed: onTogglePause,
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: setsTotal == 0 ? 0 : setsDone / setsTotal),
              duration: const Duration(milliseconds: 250),
              builder: (context, value, _) =>
                  // Live progress is "now": coral on the neutral track.
                  LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    color: colors.accent,
                    backgroundColor: colors.track,
                  ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '$setsDone of $setsTotal sets',
                style: AppText.metricTable.copyWith(fontSize: 12),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  nowLabel,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The pre-start summary: what the session asks of the user.
class _OverviewStrip extends StatelessWidget {
  final DayModel day;

  const _OverviewStrip({required this.day});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final exercises = day.blocks.fold<int>(
      0,
      (total, block) => total + block.exercises.length,
    );
    final sets = day.blocks.fold<int>(
      0,
      (total, block) =>
          total + block.exercises.fold<int>(0, (sum, e) => sum + e.targetSets),
    );
    final minutes = estimateWorkoutMinutes(day);
    final items = [
      ('Exercises', '$exercises'),
      ('Sets', '$sets'),
      ('Est. time', '${minutes}m'),
      ('Blocks', '${day.blocks.length}'),
    ];
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) VerticalDivider(width: 1, color: colors.border),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      items[i].$1,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(items[i].$2, style: AppText.metricCard),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
