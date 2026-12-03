import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/workout_estimate.dart';
import '../../../core/widgets/accent.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/ledger.dart';
import '../../../data/models/library_model.dart';
import '../../../main.dart';
import '../../catalog/catalog_providers.dart';
import '../../explore/explore_providers.dart';
import '../../workout/providers/active_workout_session_notifier.dart';
import '../program_providers.dart';
import 'exercise_picker_sheet.dart';
import 'track_builder_state.dart';

const _fallbackMuscles = [
  ('chest', 'Chest'),
  ('back', 'Back'),
  ('shoulders', 'Shoulders'),
  ('biceps', 'Biceps'),
  ('triceps', 'Triceps'),
  ('quads', 'Quads'),
  ('hamstrings', 'Hamstrings'),
  ('glutes', 'Glutes'),
  ('calves', 'Calves'),
  ('core', 'Core'),
];

class TrackBuilderScreen extends ConsumerStatefulWidget {
  final String? programId;
  final String? cloneFromProgramId;

  const TrackBuilderScreen({
    super.key,
    this.programId,
    this.cloneFromProgramId,
  });

  @override
  ConsumerState<TrackBuilderScreen> createState() => _TrackBuilderScreenState();
}

class _TrackBuilderScreenState extends ConsumerState<TrackBuilderScreen> {
  TrackDraft? _draft;
  bool _loading = true;
  bool _notFound = false;
  bool _saving = false;
  int _selectedWeekIndex = 0;
  List<String> _validationErrors = const [];
  final Set<String> _expandedDayIds = {};

  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _scheduleController = TextEditingController();
  final _weekTitleController = TextEditingController();
  final _weekFocusController = TextEditingController();
  final _scrollController = ScrollController();

  bool get _isEditing => widget.programId != null;
  bool get _isCloning => widget.cloneFromProgramId != null;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _scheduleController.dispose();
    _weekTitleController.dispose();
    _weekFocusController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final repo = ref.read(programRepositoryProvider);
    TrackDraft? loaded;

    if (widget.programId != null) {
      final existing =
          await repo.getSavedTrackById(widget.programId!) ??
          await repo.getProgramById(widget.programId!);
      if (existing != null) {
        loaded = TrackDraft.fromProgram(existing, clone: false);
      }
    } else if (widget.cloneFromProgramId != null) {
      final sourceId = widget.cloneFromProgramId!;
      final source =
          await repo.getSavedTrackById(sourceId) ??
          await repo.getProgramById(sourceId) ??
          await repo.loadBundledAssetById(sourceId);
      if (source != null) {
        loaded = TrackDraft.fromProgram(source, clone: true);
      }
    } else {
      loaded = TrackDraft.empty(isRepeatingSplit: true);
    }

    if (!mounted) return;
    if (loaded == null) {
      setState(() {
        _loading = false;
        _notFound = true;
      });
      return;
    }

    _draft = loaded;
    _nameController.text = loaded.programName;
    _descriptionController.text = loaded.description;
    _scheduleController.text = loaded.schedule;
    _selectedWeekIndex = 0;
    _syncWeekControllers();
    if (loaded.weeks.isNotEmpty && loaded.weeks.first.days.isNotEmpty) {
      _expandedDayIds.add(loaded.weeks.first.days.first.id);
    }
    setState(() {
      _loading = false;
    });
  }

  void _syncWeekControllers() {
    final draft = _draft;
    if (draft == null || draft.weeks.isEmpty) return;
    _selectedWeekIndex = _selectedWeekIndex.clamp(0, draft.weeks.length - 1);
    final week = draft.weeks[_selectedWeekIndex];
    _weekTitleController.text = week.title;
    _weekFocusController.text = week.focus ?? '';
  }

  void _mutateDraft(TrackDraft Function(TrackDraft current) transform) {
    setState(() {
      final next = transform(_draft!);
      _draft = next;
      if (_validationErrors.isNotEmpty) {
        _validationErrors = next.validate();
      }
    });
  }

  WeekDraft get _activeWeek {
    final weeks = _draft!.weeks;
    final idx = _draft!.isRepeatingSplit
        ? 0
        : _selectedWeekIndex.clamp(0, weeks.length - 1);
    return weeks[idx];
  }

  int get _activeWeekIndex {
    if (_draft!.isRepeatingSplit) return 0;
    return _selectedWeekIndex.clamp(0, _draft!.weeks.length - 1);
  }

  void _mutateActiveWeek(WeekDraft Function(WeekDraft current) transform) {
    _mutateDraft((draft) {
      final idx = draft.isRepeatingSplit
          ? 0
          : _selectedWeekIndex.clamp(0, draft.weeks.length - 1);
      final nextWeeks = List<WeekDraft>.from(draft.weeks);
      nextWeeks[idx] = transform(nextWeeks[idx]);
      return draft.copyWith(weeks: nextWeeks);
    });
  }

  void _selectWeek(int index) {
    setState(() {
      _selectedWeekIndex = index;
      _syncWeekControllers();
    });
  }

  void _addWeek() {
    final draft = _draft!;
    final nextNum = draft.weeks.length + 1;
    final added = WeekDraft.empty(number: nextNum);
    setState(() {
      _draft = draft.copyWith(weeks: [...draft.weeks, added]);
      _selectedWeekIndex = _draft!.weeks.length - 1;
      _syncWeekControllers();
      if (added.days.isNotEmpty) {
        _expandedDayIds.add(added.days.first.id);
      }
      if (_validationErrors.isNotEmpty) {
        _validationErrors = _draft!.validate();
      }
    });
  }

  void _duplicateCurrentWeek() {
    final draft = _draft!;
    final idx = _activeWeekIndex;
    final nextNum = draft.weeks.length + 1;
    final duplicated = draft.weeks[idx].duplicate(newNumber: nextNum);
    final nextWeeks = [...draft.weeks, duplicated];
    setState(() {
      _draft = draft.copyWith(weeks: nextWeeks);
      _selectedWeekIndex = nextWeeks.length - 1;
      _syncWeekControllers();
      if (duplicated.days.isNotEmpty) {
        _expandedDayIds.add(duplicated.days.first.id);
      }
      if (_validationErrors.isNotEmpty) {
        _validationErrors = _draft!.validate();
      }
    });
  }

  void _removeCurrentWeek() {
    final draft = _draft!;
    if (draft.weeks.length <= 1) return;
    final idx = _activeWeekIndex;
    final nextWeeks = List<WeekDraft>.from(draft.weeks)..removeAt(idx);
    final renumbered = [
      for (var i = 0; i < nextWeeks.length; i++)
        nextWeeks[i].copyWith(number: i + 1),
    ];
    setState(() {
      _draft = draft.copyWith(weeks: renumbered);
      _selectedWeekIndex = idx.clamp(0, renumbered.length - 1);
      _syncWeekControllers();
      if (_validationErrors.isNotEmpty) {
        _validationErrors = _draft!.validate();
      }
    });
  }

  void _addDay({required bool isRest}) {
    final week = _activeWeek;
    final newDay = DayDraft.empty(order: week.days.length + 1, isRest: isRest);
    _expandedDayIds.add(newDay.id);
    _mutateActiveWeek((w) => w.copyWith(days: [...w.days, newDay]));
  }

  void _moveDay(int index, int delta) {
    _mutateActiveWeek((w) {
      final target = index + delta;
      if (target < 0 || target >= w.days.length) return w;
      final days = List<DayDraft>.from(w.days);
      final moved = days.removeAt(index);
      days.insert(target, moved);
      final reordered = [
        for (var i = 0; i < days.length; i++) days[i].copyWith(order: i + 1),
      ];
      return w.copyWith(days: reordered);
    });
  }

  void _deleteDay(int index) {
    _mutateActiveWeek((w) {
      if (w.days.length <= 1) return w;
      final days = List<DayDraft>.from(w.days)..removeAt(index);
      final reordered = [
        for (var i = 0; i < days.length; i++) days[i].copyWith(order: i + 1),
      ];
      return w.copyWith(days: reordered);
    });
  }

  void _updateDay(int index, DayDraft updated) {
    _mutateActiveWeek((w) {
      final days = List<DayDraft>.from(w.days);
      days[index] = updated;
      return w.copyWith(days: days);
    });
  }

  Future<void> _save({required bool lockedByActiveWorkout}) async {
    if (lockedByActiveWorkout) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Finish your active workout before saving changes to this track.',
          ),
        ),
      );
      return;
    }

    final draft = _draft;
    if (draft == null || _saving) return;

    final errors = draft.validate();
    if (errors.isNotEmpty) {
      setState(() => _validationErrors = errors);
      if (_scrollController.hasClients) {
        await _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    setState(() => _saving = true);
    try {
      LibraryModel? library = ref.read(libraryProvider).value;
      if (library == null) {
        try {
          library = await ref.read(libraryProvider.future);
        } catch (_) {
          library = null;
        }
      }

      final model = draft.toProgramModel(library);
      final repo = ref.read(programRepositoryProvider);
      final saved = await repo.saveCustomTrack(
        model,
        bumpVersionIfExists: widget.programId != null,
      );

      await ref
          .read(selectedProgramIdProvider.notifier)
          .select(saved.programId);
      invalidateCatalogAndProgramProviders(ref);

      if (!mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router != null && router.canPop()) {
        router.pop(saved.programId);
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(saved.programId);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved "${saved.programName}".')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeSession = ref.watch(activeWorkoutSessionProvider);
    final lockedByActiveWorkout =
        widget.programId != null &&
        activeSession?.programId == widget.programId;

    final title = _isEditing
        ? 'Edit Track'
        : (_isCloning ? 'Clone Track' : 'Create Track');

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_notFound || _draft == null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: EmptyState(
          icon: LucideIcons600.fileWarning,
          message: 'Track not found',
          subtitle: 'The requested workout track could not be loaded.',
          actionLabel: 'Go back',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }

    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final draft = _draft!;
    final week = _activeWeek;
    final library = ref.watch(libraryProvider).value;
    final muscleOptions = library != null && library.muscles.isNotEmpty
        ? [for (final m in library.muscles) (m.id, m.name)]
        : _fallbackMuscles;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (lockedByActiveWorkout) ...[
                  Container(
                    key: const Key('activeWorkoutGuardNotice'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.warningContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          LucideIcons600.triangleAlert,
                          size: 18,
                          color: colors.warning,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'An active workout is running on this track. Finish your session before saving edits.',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_validationErrors.isNotEmpty) ...[
                  Container(
                    key: const Key('trackBuilderValidationErrors'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons600.circleAlert,
                              size: 16,
                              color: colors.error,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Please fix before saving',
                              style: textTheme.titleSmall?.copyWith(
                                color: colors.error,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final err in _validationErrors)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '• $err',
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _buildMetadataCard(colors, textTheme, draft),
                const SizedBox(height: 14),
                _buildWeeksCard(colors, textTheme, draft, week),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: ModuleHeader(
                        draft.isRepeatingSplit
                            ? 'Weekly Cycle Days'
                            : 'Week ${week.number} Days',
                        subtitle:
                            '${week.days.length} ${week.days.length == 1 ? 'day' : 'days'}',
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('addTrainingDayButton'),
                      onPressed: () => _addDay(isRest: false),
                      icon: const Icon(LucideIcons600.plus, size: 16),
                      label: const Text('Day'),
                    ),
                    TextButton.icon(
                      key: const Key('addRestDayButton'),
                      onPressed: () => _addDay(isRest: true),
                      icon: const Icon(LucideIcons600.moon, size: 16),
                      label: const Text('Rest'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < week.days.length; i++) ...[
                  _DayEditorCard(
                    key: ValueKey(week.days[i].id),
                    day: week.days[i],
                    dayIndex: i,
                    totalDays: week.days.length,
                    expanded: _expandedDayIds.contains(week.days[i].id),
                    muscleOptions: muscleOptions,
                    preferredSetting: draft.setting,
                    onToggleExpanded: () {
                      setState(() {
                        final id = week.days[i].id;
                        if (_expandedDayIds.contains(id)) {
                          _expandedDayIds.remove(id);
                        } else {
                          _expandedDayIds.add(id);
                        }
                      });
                    },
                    onMoveUp: i > 0 ? () => _moveDay(i, -1) : null,
                    onMoveDown: i < week.days.length - 1
                        ? () => _moveDay(i, 1)
                        : null,
                    onDelete: week.days.length > 1
                        ? () => _deleteDay(i)
                        : null,
                    onChanged: (updated) => _updateDay(i, updated),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: colors.card,
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: SafeArea(
              top: false,
              child: AccentButton(
                key: const Key('saveTrackButton'),
                icon: LucideIcons600.check,
                label: _saving ? 'Saving...' : 'Save Track',
                onPressed: (_saving || lockedByActiveWorkout)
                    ? null
                    : () => _save(
                        lockedByActiveWorkout: lockedByActiveWorkout,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetadataCard(
    AppColors colors,
    TextTheme textTheme,
    TrackDraft draft,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ModuleHeader('Track details'),
          const SizedBox(height: 14),
          Text(
            'Track name',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('trackNameField'),
            controller: _nameController,
            maxLength: 80,
            onChanged: (v) => _mutateDraft((d) => d.copyWith(programName: v)),
            decoration: const InputDecoration(
              hintText: 'e.g. Upper / Lower Hypertrophy',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Description (optional)',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('trackDescriptionField'),
            controller: _descriptionController,
            maxLines: 2,
            onChanged: (v) => _mutateDraft((d) => d.copyWith(description: v)),
            decoration: const InputDecoration(
              hintText: 'Goals, progression style, or equipment notes',
            ),
          ),
          const SizedBox(height: 14),
          const MicroLabel('Track format'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AccentChip(
                key: const Key('format-repeating-split'),
                label: 'Repeating Split (1 week)',
                dense: true,
                selected: draft.isRepeatingSplit,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _mutateDraft((d) => d.copyWith(isRepeatingSplit: true));
                },
              ),
              AccentChip(
                key: const Key('format-multi-week'),
                label: 'Multi-week Program',
                dense: true,
                selected: !draft.isRepeatingSplit,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _mutateDraft((d) => d.copyWith(isRepeatingSplit: false));
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          const MicroLabel('Setting'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in trackSettingOptions)
                AccentChip(
                  key: ValueKey('setting-$s'),
                  label: trackSettingLabel(s),
                  dense: true,
                  selected: draft.setting == s,
                  onTap: () => _mutateDraft(
                    (d) => d.copyWith(setting: s, sourceNote: ''),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const MicroLabel('Level'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final level in trackLevelOptions)
                AccentChip(
                  key: ValueKey('level-$level'),
                  label: level,
                  dense: true,
                  selected: draft.level == level,
                  onTap: () => _mutateDraft(
                    (d) => d.copyWith(level: level, sourceNote: ''),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Schedule note (optional)',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('trackScheduleField'),
            controller: _scheduleController,
            onChanged: (v) => _mutateDraft(
              (d) => d.copyWith(schedule: v, sourceNote: ''),
            ),
            decoration: const InputDecoration(
              hintText: 'e.g. Mon / Wed / Fri',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeksCard(
    AppColors colors,
    TextTheme textTheme,
    TrackDraft draft,
    WeekDraft week,
  ) {
    if (draft.isRepeatingSplit) {
      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ModuleHeader(
              'Cycle Details',
              subtitle:
                  'Single-week repeating split. Cycles advance automatically when all training days finish.',
            ),
            const SizedBox(height: 12),
            Text(
              'Cycle title',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('weekTitleField'),
              controller: _weekTitleController,
              onChanged: (v) => _mutateActiveWeek((w) => w.copyWith(title: v)),
              decoration: const InputDecoration(hintText: 'e.g. Base Split'),
            ),
            const SizedBox(height: 10),
            Text(
              'Focus (optional)',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('weekFocusField'),
              controller: _weekFocusController,
              onChanged: (v) => _mutateActiveWeek((w) => w.copyWith(focus: v)),
              decoration: const InputDecoration(
                hintText: 'e.g. Add 2.5 kg when you hit top reps',
              ),
            ),
          ],
        ),
      );
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ModuleHeader(
            'Weeks',
            subtitle:
                '${draft.weeks.length} ${draft.weeks.length == 1 ? 'week' : 'weeks'} in program',
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < draft.weeks.length; i++) ...[
                  AccentChip(
                    key: ValueKey('week-chip-${i + 1}'),
                    label: 'Week ${i + 1}',
                    dense: true,
                    selected: i == _activeWeekIndex,
                    onTap: () => _selectWeek(i),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('addWeekButton'),
                onPressed: _addWeek,
                icon: const Icon(LucideIcons600.plus, size: 16),
                label: const Text('Add week'),
              ),
              OutlinedButton.icon(
                key: const Key('duplicateWeekButton'),
                onPressed: _duplicateCurrentWeek,
                icon: const Icon(LucideIcons600.copy, size: 16),
                label: const Text('Duplicate week'),
              ),
              if (draft.weeks.length > 1)
                OutlinedButton.icon(
                  key: const Key('removeWeekButton'),
                  onPressed: _removeCurrentWeek,
                  icon: Icon(
                    LucideIcons600.trash2,
                    size: 16,
                    color: colors.error,
                  ),
                  label: Text(
                    'Remove',
                    style: TextStyle(color: colors.error),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Week ${week.number} title',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('weekTitleField'),
            controller: _weekTitleController,
            onChanged: (v) => _mutateActiveWeek((w) => w.copyWith(title: v)),
            decoration: const InputDecoration(hintText: 'e.g. Accumulation'),
          ),
          const SizedBox(height: 10),
          Text(
            'Week focus (optional)',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('weekFocusField'),
            controller: _weekFocusController,
            onChanged: (v) => _mutateActiveWeek((w) => w.copyWith(focus: v)),
            decoration: const InputDecoration(
              hintText: 'Optional weekly cue or progression target',
            ),
          ),
        ],
      ),
    );
  }
}

class _DayEditorCard extends StatefulWidget {
  final DayDraft day;
  final int dayIndex;
  final int totalDays;
  final bool expanded;
  final List<(String, String)> muscleOptions;
  final String preferredSetting;
  final VoidCallback onToggleExpanded;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onDelete;
  final ValueChanged<DayDraft> onChanged;

  const _DayEditorCard({
    super.key,
    required this.day,
    required this.dayIndex,
    required this.totalDays,
    required this.expanded,
    required this.muscleOptions,
    required this.preferredSetting,
    required this.onToggleExpanded,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
    required this.onChanged,
  });

  @override
  State<_DayEditorCard> createState() => _DayEditorCardState();
}

class _DayEditorCardState extends State<_DayEditorCard> {
  late final TextEditingController _nameController;
  late final TextEditingController _durationController;
  late final TextEditingController _instructionsController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.day.name);
    _durationController = TextEditingController(
      text: widget.day.durationMinutes?.toString() ?? '',
    );
    _instructionsController = TextEditingController(
      text: widget.day.instructions ?? '',
    );
  }

  @override
  void didUpdateWidget(_DayEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day.name != widget.day.name &&
        _nameController.text != widget.day.name) {
      _nameController.text = widget.day.name;
    }
    final expectedDur = widget.day.durationMinutes?.toString() ?? '';
    if (oldWidget.day.durationMinutes != widget.day.durationMinutes &&
        _durationController.text != expectedDur) {
      _durationController.text = expectedDur;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _durationController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  void _addBlock() {
    final day = widget.day;
    final nextBlock = BlockDraft.empty(index: day.blocks.length + 1);
    widget.onChanged(day.copyWith(blocks: [...day.blocks, nextBlock]));
  }

  void _updateBlock(int index, BlockDraft updated) {
    final blocks = List<BlockDraft>.from(widget.day.blocks);
    blocks[index] = updated;
    widget.onChanged(widget.day.copyWith(blocks: blocks));
  }

  void _deleteBlock(int index) {
    if (widget.day.blocks.length <= 1) return;
    final blocks = List<BlockDraft>.from(widget.day.blocks)..removeAt(index);
    widget.onChanged(widget.day.copyWith(blocks: blocks));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final day = widget.day;
    final exerciseCount = day.blocks.fold<int>(
      0,
      (sum, b) => sum + b.exercises.length,
    );
    final estMins = day.durationMinutes ??
        estimateWorkoutMinutes(day.toDayModel(order: day.order));

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('day-header-${day.id}'),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            onTap: widget.onToggleExpanded,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: day.isRestDay
                        ? Icon(
                            LucideIcons600.moon,
                            size: 16,
                            color: colors.textSecondary,
                          )
                        : Text(
                            '${widget.dayIndex + 1}',
                            style: AppText.metricTable,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          day.name.trim().isEmpty
                              ? 'Day ${widget.dayIndex + 1}'
                              : day.name,
                          style: textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          day.isRestDay
                              ? 'Rest day · nothing to log'
                              : '${day.blocks.length} ${day.blocks.length == 1 ? 'block' : 'blocks'} · $exerciseCount exercises · ~$estMins min',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: ValueKey('day-up-${day.id}'),
                    tooltip: 'Move day up',
                    icon: const Icon(LucideIcons600.arrowUp, size: 16),
                    onPressed: widget.onMoveUp,
                  ),
                  IconButton(
                    key: ValueKey('day-down-${day.id}'),
                    tooltip: 'Move day down',
                    icon: const Icon(LucideIcons600.arrowDown, size: 16),
                    onPressed: widget.onMoveDown,
                  ),
                  if (widget.onDelete != null)
                    IconButton(
                      key: ValueKey('day-delete-${day.id}'),
                      tooltip: 'Delete day',
                      icon: Icon(
                        LucideIcons600.trash2,
                        size: 16,
                        color: colors.error,
                      ),
                      onPressed: widget.onDelete,
                    ),
                  Icon(
                    widget.expanded
                        ? LucideIcons600.chevronUp
                        : LucideIcons600.chevronDown,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          if (widget.expanded) ...[
            Divider(color: colors.divider, height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Day name',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    key: ValueKey('day-name-${day.id}'),
                    controller: _nameController,
                    onChanged: (v) => widget.onChanged(day.copyWith(name: v)),
                    decoration: const InputDecoration(
                      hintText: 'e.g. Upper Body, Easy Run',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: ValueKey('day-rest-${day.id}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text('Rest day', style: textTheme.bodyMedium),
                      subtitle: Text(
                        'Rest days do not require exercises or logging',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      value: day.isRestDay,
                      onChanged: (isRest) {
                        if (isRest) {
                          widget.onChanged(day.copyWith(type: 'rest'));
                        } else {
                          widget.onChanged(
                            day.copyWith(
                              type: 'strength',
                              blocks: day.blocks.isEmpty
                                  ? [BlockDraft.empty(index: 1)]
                                  : day.blocks,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  if (!day.isRestDay) ...[
                    const SizedBox(height: 10),
                    const MicroLabel('Target muscles'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (id, label) in widget.muscleOptions)
                          AccentChip(
                            key: ValueKey('day-muscle-${day.id}-$id'),
                            label: label,
                            dense: true,
                            selected: day.muscles.contains(id),
                            onTap: () {
                              final next = List<String>.from(day.muscles);
                              if (next.contains(id)) {
                                next.remove(id);
                              } else {
                                next.add(id);
                              }
                              widget.onChanged(day.copyWith(muscles: next));
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const MicroLabel('Duration (minutes)'),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        AccentChip(
                          key: ValueKey('day-duration-auto-${day.id}'),
                          label: 'Auto',
                          dense: true,
                          selected: day.durationMinutes == null,
                          onTap: () {
                            _durationController.clear();
                            widget.onChanged(
                              day.copyWith(clearDurationMinutes: true),
                            );
                          },
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            key: ValueKey('day-duration-${day.id}'),
                            controller: _durationController,
                            keyboardType: TextInputType.number,
                            style: AppText.metricTable,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'Custom minutes (e.g. 45)',
                            ),
                            onChanged: (v) {
                              final parsed = int.tryParse(v.trim());
                              if (parsed == null || parsed <= 0) {
                                widget.onChanged(
                                  day.copyWith(clearDurationMinutes: true),
                                );
                              } else {
                                widget.onChanged(
                                  day.copyWith(durationMinutes: parsed),
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Day instructions (optional)',
                      style: textTheme.labelMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: ValueKey('day-instructions-${day.id}'),
                      controller: _instructionsController,
                      onChanged: (v) =>
                          widget.onChanged(day.copyWith(instructions: v)),
                      decoration: const InputDecoration(
                        hintText: 'Warm-up notes or RPE guidance',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(child: MicroLabel('Blocks')),
                        TextButton.icon(
                          key: ValueKey('add-block-${day.id}'),
                          onPressed: _addBlock,
                          icon: const Icon(LucideIcons600.plus, size: 15),
                          label: const Text('Add block'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (var bi = 0; bi < day.blocks.length; bi++) ...[
                      _BlockEditorCard(
                        key: ValueKey(day.blocks[bi].id),
                        block: day.blocks[bi],
                        blockIndex: bi,
                        preferredSetting: widget.preferredSetting,
                        onDelete: day.blocks.length > 1
                            ? () => _deleteBlock(bi)
                            : null,
                        onChanged: (updated) => _updateBlock(bi, updated),
                      ),
                      if (bi < day.blocks.length - 1) const SizedBox(height: 10),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BlockEditorCard extends StatefulWidget {
  final BlockDraft block;
  final int blockIndex;
  final String preferredSetting;
  final VoidCallback? onDelete;
  final ValueChanged<BlockDraft> onChanged;

  const _BlockEditorCard({
    super.key,
    required this.block,
    required this.blockIndex,
    required this.preferredSetting,
    required this.onDelete,
    required this.onChanged,
  });

  @override
  State<_BlockEditorCard> createState() => _BlockEditorCardState();
}

class _BlockEditorCardState extends State<_BlockEditorCard> {
  late final TextEditingController _nameController;
  late final TextEditingController _instructionsController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.block.name);
    _instructionsController = TextEditingController(
      text: widget.block.instructions ?? '',
    );
  }

  @override
  void didUpdateWidget(_BlockEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.name != widget.block.name &&
        _nameController.text != widget.block.name) {
      _nameController.text = widget.block.name;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  Future<void> _pickBlockType() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) {
        final colors = context.colors;
        final textTheme = Theme.of(context).textTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Block type', style: textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in supportedBlockTypes)
                    AccentChip(
                      key: ValueKey('block-type-${option.id}'),
                      label: option.label,
                      dense: true,
                      selected: widget.block.type == option.id,
                      onTap: () => Navigator.of(context).pop(option.id),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Straight is standard; supersets and circuits group exercises together.',
                style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        );
      },
    );
    if (chosen != null) {
      widget.onChanged(widget.block.copyWith(type: chosen));
    }
  }

  Future<void> _pickCustomRestSeconds() async {
    final controller = TextEditingController(
      text: '${widget.block.restSeconds}',
    );
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Custom rest timer'),
        content: TextField(
          key: const Key('customRestSecondsField'),
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: AppText.metricCard,
          decoration: const InputDecoration(labelText: 'Seconds (0 or more)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final secs = int.tryParse(controller.text.trim());
              if (secs != null && secs >= 0) {
                Navigator.of(context).pop(secs);
              }
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) {
      widget.onChanged(widget.block.copyWith(restSeconds: result));
    }
  }

  Future<void> _addExercise() async {
    final picked = await showExercisePickerSheet(
      context,
      preferredSetting: widget.preferredSetting,
    );
    if (picked == null) return;
    final exercises = [
      ...widget.block.exercises,
      picked.copyWith(order: widget.block.exercises.length + 1),
    ];
    widget.onChanged(widget.block.copyWith(exercises: exercises));
  }

  Future<void> _editExercise(int index) async {
    final existing = widget.block.exercises[index];
    final updated = await showExercisePickerSheet(
      context,
      initial: existing,
      preferredSetting: widget.preferredSetting,
    );
    if (updated == null) return;
    final exercises = List<ExerciseDraft>.from(widget.block.exercises);
    exercises[index] = updated.copyWith(order: index + 1);
    widget.onChanged(widget.block.copyWith(exercises: exercises));
  }

  void _moveExercise(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= widget.block.exercises.length) return;
    final list = List<ExerciseDraft>.from(widget.block.exercises);
    final moved = list.removeAt(index);
    list.insert(target, moved);
    widget.onChanged(
      widget.block.copyWith(
        exercises: [
          for (var i = 0; i < list.length; i++) list[i].copyWith(order: i + 1),
        ],
      ),
    );
  }

  void _deleteExercise(int index) {
    final list = List<ExerciseDraft>.from(widget.block.exercises)
      ..removeAt(index);
    widget.onChanged(
      widget.block.copyWith(
        exercises: [
          for (var i = 0; i < list.length; i++) list[i].copyWith(order: i + 1),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final block = widget.block;
    final isPresetRest = restSecondPresets.contains(block.restSeconds);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('block-name-${block.id}'),
                  controller: _nameController,
                  style: textTheme.titleSmall,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Block name',
                  ),
                  onChanged: (v) =>
                      widget.onChanged(block.copyWith(name: v)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: ValueKey('block-type-btn-${block.id}'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _pickBlockType,
                child: Text(blockTypeLabel(block.type)),
              ),
              if (widget.onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  key: ValueKey('block-delete-${block.id}'),
                  tooltip: 'Delete block',
                  icon: Icon(
                    LucideIcons600.trash2,
                    size: 16,
                    color: colors.error,
                  ),
                  onPressed: widget.onDelete,
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          const MicroLabel('Rest between sets'),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final sec in restSecondPresets) ...[
                  AccentChip(
                    key: ValueKey('rest-${block.id}-$sec'),
                    label: '${sec}s',
                    dense: true,
                    selected: block.restSeconds == sec,
                    onTap: () =>
                        widget.onChanged(block.copyWith(restSeconds: sec)),
                  ),
                  const SizedBox(width: 6),
                ],
                AccentChip(
                  key: ValueKey('rest-${block.id}-custom'),
                  label: isPresetRest
                      ? 'Custom'
                      : 'Custom (${block.restSeconds}s)',
                  dense: true,
                  selected: !isPresetRest,
                  onTap: _pickCustomRestSeconds,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: ValueKey('block-instructions-${block.id}'),
            controller: _instructionsController,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Block instructions (optional)',
            ),
            onChanged: (v) =>
                widget.onChanged(block.copyWith(instructions: v)),
          ),
          const SizedBox(height: 10),
          if (block.exercises.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No exercises yet. Add from the library or create a custom movement.',
                style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
              ),
            )
          else
            for (var ei = 0; ei < block.exercises.length; ei++) ...[
              if (ei > 0) Divider(color: colors.divider, height: 1),
              _ExerciseDraftRow(
                exercise: block.exercises[ei],
                onEdit: () => _editExercise(ei),
                onMoveUp: ei > 0 ? () => _moveExercise(ei, -1) : null,
                onMoveDown: ei < block.exercises.length - 1
                    ? () => _moveExercise(ei, 1)
                    : null,
                onDelete: () => _deleteExercise(ei),
              ),
            ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: ValueKey('add-exercise-${block.id}'),
            onPressed: _addExercise,
            icon: const Icon(LucideIcons600.plus, size: 16),
            label: const Text('Add exercise'),
          ),
        ],
      ),
    );
  }
}

class _ExerciseDraftRow extends StatelessWidget {
  final ExerciseDraft exercise;
  final VoidCallback onEdit;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onDelete;

  const _ExerciseDraftRow({
    required this.exercise,
    required this.onEdit,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onEdit,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise.name,
                    style: textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        exercise.effectivePrescription,
                        style: AppText.metricTable.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      Text(
                        logModeLabel(exercise.logMode),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (onMoveUp != null)
            IconButton(
              tooltip: 'Move exercise up',
              visualDensity: VisualDensity.compact,
              icon: const Icon(LucideIcons600.arrowUp, size: 15),
              onPressed: onMoveUp,
            ),
          if (onMoveDown != null)
            IconButton(
              tooltip: 'Move exercise down',
              visualDensity: VisualDensity.compact,
              icon: const Icon(LucideIcons600.arrowDown, size: 15),
              onPressed: onMoveDown,
            ),
          IconButton(
            key: ValueKey('edit-ex-${exercise.id}'),
            tooltip: 'Edit ${exercise.name}',
            visualDensity: VisualDensity.compact,
            icon: const Icon(LucideIcons600.pencil, size: 15),
            onPressed: onEdit,
          ),
          IconButton(
            key: ValueKey('delete-ex-${exercise.id}'),
            tooltip: 'Remove ${exercise.name}',
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons600.x, size: 16, color: colors.error),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
