import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/accent.dart';
import '../../../core/widgets/sliding_segmented_control.dart';
import '../../../data/models/library_model.dart';
import '../../explore/explore_providers.dart';
import '../../explore/widgets/exercise_detail.dart';
import 'track_builder_state.dart';

/// Opens the exercise picker / custom exercise editor sheet.
///
/// Pass [initial] to edit an existing [ExerciseDraft] while preserving its
/// `id` and `libraryId`. When [initial] is `null`, the user can pick from
/// `libraryProvider` or author a custom exercise, always minting a fresh
/// unique instance `id`.
Future<ExerciseDraft?> showExercisePickerSheet(
  BuildContext context, {
  ExerciseDraft? initial,
  String? preferredSetting,
}) {
  return showModalBottomSheet<ExerciseDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => ExercisePickerSheet(
      initial: initial,
      preferredSetting: preferredSetting,
    ),
  );
}

class ExercisePickerSheet extends ConsumerStatefulWidget {
  final ExerciseDraft? initial;
  final String? preferredSetting;

  const ExercisePickerSheet({
    super.key,
    this.initial,
    this.preferredSetting,
  });

  @override
  ConsumerState<ExercisePickerSheet> createState() =>
      _ExercisePickerSheetState();
}

enum _SettingFilter { all, gym, home }

class _ExercisePickerSheetState extends ConsumerState<ExercisePickerSheet> {
  // 0 = From Library, 1 = Custom
  late int _tab;
  LibraryExercise? _selectedLibraryExercise;

  final _searchController = TextEditingController();
  late _SettingFilter _settingFilter;
  String? _muscleFilter;

  final _nameController = TextEditingController();
  final _setsController = TextEditingController(text: '3');
  final _repsController = TextEditingController(text: '10');
  final _durationController = TextEditingController(text: '45');
  final _distanceController = TextEditingController(text: '400');
  final _repTargetController = TextEditingController(text: '100');
  final _instructionsController = TextEditingController();
  final _videoUrlController = TextEditingController();

  late String _logMode;
  bool _distanceInKm = false;
  String? _errorText;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _tab = 1;
      _logMode = initial.logMode;
      _nameController.text = initial.name;
      _setsController.text = '${initial.targetSets}';
      _repsController.text = initial.repsLabel ?? '10';
      _durationController.text =
          '${initial.durationSeconds ?? initial.repScheme?.whereType<int>().firstOrNull ?? 45}';
      final meters = initial.distanceMeters;
      if (meters != null && meters >= 1000 && meters % 1000 == 0) {
        _distanceInKm = true;
        _distanceController.text = (meters / 1000).toStringAsFixed(
          meters % 1000 == 0 ? 0 : 2,
        );
      } else if (meters != null && meters >= 1000) {
        _distanceInKm = true;
        _distanceController.text = (meters / 1000)
            .toStringAsFixed(2)
            .replaceFirst(RegExp(r'\.?0+$'), '');
      } else {
        _distanceInKm = false;
        _distanceController.text =
            meters != null ? '${meters.round()}' : '400';
      }
      _repTargetController.text = '${initial.repTarget ?? 100}';
      _instructionsController.text = initial.instructions ?? '';
      _videoUrlController.text = initial.videoUrl ?? '';
    } else {
      _tab = 0;
      _logMode = 'weightReps';
    }

    switch (widget.preferredSetting) {
      case 'gym':
        _settingFilter = _SettingFilter.gym;
        break;
      case 'home':
        _settingFilter = _SettingFilter.home;
        break;
      default:
        _settingFilter = _SettingFilter.all;
        break;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _nameController.dispose();
    _setsController.dispose();
    _repsController.dispose();
    _durationController.dispose();
    _distanceController.dispose();
    _repTargetController.dispose();
    _instructionsController.dispose();
    _videoUrlController.dispose();
    super.dispose();
  }

  void _selectLibraryExercise(LibraryExercise ex) {
    setState(() {
      _selectedLibraryExercise = ex;
      _nameController.text = ex.name;
      _logMode = ex.timed ? 'time' : 'weightReps';
      _setsController.text = '3';
      _repsController.text = '10';
      _durationController.text = '45';
      _errorText = null;
    });
  }

  int get _parsedSets => int.tryParse(_setsController.text.trim()) ?? 0;

  double? get _parsedDistanceMeters {
    final val = double.tryParse(_distanceController.text.trim());
    if (val == null || val <= 0) return null;
    return _distanceInKm ? val * 1000 : val;
  }

  int? get _parsedDurationSeconds {
    final val = int.tryParse(_durationController.text.trim());
    return (val != null && val > 0) ? val : null;
  }

  int? get _parsedRepTarget {
    final val = int.tryParse(_repTargetController.text.trim());
    return (val != null && val > 0) ? val : null;
  }

  String _previewPrescription() {
    final sets = _parsedSets < 1 ? 1 : _parsedSets;
    final (repsLabel, repScheme) = parseRepsInput(_repsController.text, sets);
    return formatExercisePrescription(
      logMode: _logMode,
      targetSets: sets,
      repsLabel: repsLabel,
      repScheme: repScheme,
      repTarget: _parsedRepTarget,
      durationSeconds: _parsedDurationSeconds,
      distanceMeters: _parsedDistanceMeters,
    );
  }

  void _submit() {
    final isLibrarySelected =
        !_isEditing && _tab == 0 && _selectedLibraryExercise != null;
    final name = isLibrarySelected
        ? _selectedLibraryExercise!.name
        : _nameController.text.trim();

    if (name.isEmpty) {
      setState(() => _errorText = 'Enter an exercise name.');
      return;
    }

    final sets = _parsedSets;
    if (sets < 1) {
      setState(() => _errorText = 'Sets must be at least 1.');
      return;
    }

    int? durationSeconds;
    double? distanceMeters;
    int? repTarget;
    String? repsLabel;
    List<int?>? repScheme;
    String? repUnit;

    if (_logMode == 'time') {
      durationSeconds = _parsedDurationSeconds;
      if (durationSeconds == null || durationSeconds <= 0) {
        setState(() => _errorText = 'Enter a duration in seconds (> 0).');
        return;
      }
      repScheme = [durationSeconds];
      repUnit = 'sec';
    } else if (_logMode == 'distance') {
      distanceMeters = _parsedDistanceMeters;
      if (distanceMeters == null || distanceMeters <= 0) {
        setState(() => _errorText = 'Enter a distance greater than 0.');
        return;
      }
    } else if (_logMode == 'cumulative') {
      repTarget = _parsedRepTarget;
      if (repTarget == null || repTarget <= 0) {
        setState(() => _errorText = 'Enter a rep target greater than 0.');
        return;
      }
    } else {
      final parsed = parseRepsInput(_repsController.text, sets);
      repsLabel = parsed.$1;
      repScheme = parsed.$2;
    }

    final instructions = _instructionsController.text.trim();
    final videoUrl = _videoUrlController.text.trim();

    final initial = widget.initial;
    final result = ExerciseDraft(
      id: initial?.id ?? TrackIdGenerator.mint('ex'),
      order: initial?.order ?? 1,
      name: name,
      logMode: _logMode,
      targetSets: sets,
      repScheme: repScheme,
      repTarget: repTarget,
      repUnit: repUnit,
      durationSeconds: durationSeconds,
      distanceMeters: distanceMeters,
      repsLabel: repsLabel,
      instructions: instructions.isEmpty ? null : instructions,
      side: initial?.side,
      libraryId: isLibrarySelected
          ? _selectedLibraryExercise!.id
          : initial?.libraryId,
      videoUrl: videoUrl.isEmpty ? null : videoUrl,
      preservedPrescription: null,
    );

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final libraryAsync = ref.watch(libraryProvider);
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      snap: true,
      snapSizes: const [0.55, 0.88, 0.95],
      builder: (context, scrollController) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: keyboardBottom > 0 ? keyboardBottom : safeBottom,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isEditing ? 'Edit Exercise' : 'Add Exercise',
                        style: textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(LucideIcons600.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              if (!_isEditing) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SlidingSegmentedControl(
                    labels: const ['From Library', 'Custom'],
                    position: _tab.toDouble(),
                    onSelected: (index) {
                      setState(() {
                        _tab = index;
                        _errorText = null;
                      });
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Expanded(
                child: (!_isEditing && _tab == 0)
                    ? _buildLibraryTab(
                        context,
                        libraryAsync,
                        scrollController,
                        colors,
                        textTheme,
                      )
                    : _buildConfigForm(
                        context,
                        scrollController,
                        colors,
                        textTheme,
                        showNameField: true,
                        libraryExercise: null,
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLibraryTab(
    BuildContext context,
    AsyncValue<LibraryModel> libraryAsync,
    ScrollController scrollController,
    AppColors colors,
    TextTheme textTheme,
  ) {
    return libraryAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Could not load exercise library: $err',
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ),
      ),
      data: (library) {
        if (_selectedLibraryExercise != null) {
          return _buildConfigForm(
            context,
            scrollController,
            colors,
            textTheme,
            showNameField: false,
            libraryExercise: _selectedLibraryExercise,
          );
        }

        final (gymIds, homeIds) = _settingExerciseIds(library);
        final query = _searchController.text.trim().toLowerCase();
        final words = query
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();

        final filtered = library.exercises.values.where((ex) {
          if (_settingFilter == _SettingFilter.gym && !gymIds.contains(ex.id)) {
            return false;
          }
          if (_settingFilter == _SettingFilter.home &&
              !homeIds.contains(ex.id)) {
            return false;
          }
          if (_muscleFilter != null &&
              !ex.primary.contains(_muscleFilter) &&
              !ex.secondary.contains(_muscleFilter)) {
            return false;
          }
          if (words.isNotEmpty) {
            final nameLower = ex.name.toLowerCase();
            final eqLower = ex.equipment.toLowerCase();
            if (!words.every(
              (w) => nameLower.contains(w) || eqLower.contains(w),
            )) {
              return false;
            }
          }
          return true;
        }).toList()..sort((a, b) => a.name.compareTo(b.name));

        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            SizedBox(
              height: 46,
              child: TextField(
                key: const Key('pickerLibrarySearch'),
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                style: textTheme.bodyMedium,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  hintText: 'Search ${library.exercises.length} exercises',
                  prefixIcon: const Icon(LucideIcons600.search, size: 18),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(LucideIcons600.x, size: 18),
                          onPressed: () => setState(_searchController.clear),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  AccentChip(
                    key: const ValueKey('picker-setting-all'),
                    label: 'All settings',
                    dense: true,
                    selected: _settingFilter == _SettingFilter.all,
                    onTap: () =>
                        setState(() => _settingFilter = _SettingFilter.all),
                  ),
                  const SizedBox(width: 8),
                  AccentChip(
                    key: const ValueKey('picker-setting-gym'),
                    label: 'Gym',
                    dense: true,
                    selected: _settingFilter == _SettingFilter.gym,
                    onTap: () =>
                        setState(() => _settingFilter = _SettingFilter.gym),
                  ),
                  const SizedBox(width: 8),
                  AccentChip(
                    key: const ValueKey('picker-setting-home'),
                    label: 'Home',
                    dense: true,
                    selected: _settingFilter == _SettingFilter.home,
                    onTap: () =>
                        setState(() => _settingFilter = _SettingFilter.home),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  AccentChip(
                    key: const ValueKey('picker-muscle-all'),
                    label: 'All muscles',
                    dense: true,
                    selected: _muscleFilter == null,
                    onTap: () => setState(() => _muscleFilter = null),
                  ),
                  const SizedBox(width: 8),
                  for (final m in library.muscles) ...[
                    AccentChip(
                      key: ValueKey('picker-muscle-${m.id}'),
                      label: m.name,
                      dense: true,
                      selected: _muscleFilter == m.id,
                      onTap: () => setState(() => _muscleFilter = m.id),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            MicroLabel('${filtered.length} exercises'),
            const SizedBox(height: 8),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No matching exercises. Try clearing filters or switch to Custom.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              )
            else
              for (final ex in filtered)
                _LibraryExerciseRow(
                  exercise: ex,
                  library: library,
                  onTap: () => _selectLibraryExercise(ex),
                  onPreview: () => showExerciseDetailSheet(context, ex.id),
                ),
          ],
        );
      },
    );
  }

  Widget _buildConfigForm(
    BuildContext context,
    ScrollController scrollController,
    AppColors colors,
    TextTheme textTheme, {
    required bool showNameField,
    required LibraryExercise? libraryExercise,
  }) {
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        if (libraryExercise != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MicroLabel(
                        libraryExercise.equipment.isEmpty
                            ? 'Library Exercise'
                            : libraryExercise.equipment,
                      ),
                      const SizedBox(height: 4),
                      Text(libraryExercise.name, style: textTheme.titleMedium),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Preview form and steps',
                  icon: const Icon(LucideIcons600.info, size: 20),
                  onPressed: () =>
                      showExerciseDetailSheet(context, libraryExercise.id),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _selectedLibraryExercise = null;
                    _errorText = null;
                  }),
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (showNameField) ...[
          Text(
            'Exercise name',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('pickerCustomName'),
            controller: _nameController,
            onChanged: (_) => setState(() => _errorText = null),
            decoration: const InputDecoration(
              hintText: 'e.g. Tempo Run, Incline Dumbbell Press',
            ),
          ),
          if (widget.initial?.libraryId != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showExerciseDetailSheet(
                  context,
                  widget.initial!.libraryId!,
                ),
                icon: const Icon(LucideIcons600.info, size: 16),
                label: const Text('View library form & steps'),
              ),
            ),
          ],
          const SizedBox(height: 14),
        ],
        const MicroLabel('Log mode'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in supportedLogModes)
              AccentChip(
                key: ValueKey('picker-mode-${option.id}'),
                label: option.label,
                dense: true,
                selected: _logMode == option.id,
                onTap: () {
                  setState(() {
                    _logMode = option.id;
                    if (_logMode == 'distance' || _logMode == 'cumulative') {
                      if (_setsController.text.trim() == '3') {
                        _setsController.text = '1';
                      }
                    }
                    _errorText = null;
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sets',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('pickerSetsField'),
                    controller: _setsController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() => _errorText = null),
                    style: AppText.metricCard,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: _buildModeTargetField(colors, textTheme),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              Text(
                'Prescription preview',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                _previewPrescription(),
                key: const Key('pickerPrescriptionPreview'),
                style: AppText.metricTable,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Instructions (optional)',
          style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 6),
        TextField(
          key: const Key('pickerInstructionsField'),
          controller: _instructionsController,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'Coaching cues, tempo, or pacing notes',
          ),
        ),
        if (showNameField) ...[
          const SizedBox(height: 14),
          Text(
            'Form video URL (optional)',
            style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('pickerVideoUrlField'),
            controller: _videoUrlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'https://...',
            ),
          ),
        ],
        if (_errorText != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.errorContainer,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Row(
              children: [
                Icon(LucideIcons600.circleAlert, size: 16, color: colors.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _errorText!,
                    style: textTheme.bodySmall?.copyWith(color: colors.error),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const Key('pickerConfirmButton'),
          onPressed: _submit,
          icon: Icon(
            _isEditing ? LucideIcons600.check : LucideIcons600.plus,
            size: 18,
          ),
          label: Text(_isEditing ? 'Save Exercise' : 'Add Exercise'),
        ),
      ],
    );
  }

  Widget _buildModeTargetField(AppColors colors, TextTheme textTheme) {
    switch (_logMode) {
      case 'time':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Duration (seconds)',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('pickerDurationField'),
              controller: _durationController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _errorText = null),
              style: AppText.metricCard,
            ),
          ],
        );
      case 'distance':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Distance (${_distanceInKm ? 'km' : 'm'})',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                GestureDetector(
                  key: const Key('pickerDistanceUnitToggle'),
                  onTap: () => setState(() => _distanceInKm = !_distanceInKm),
                  child: MicroLabel(
                    _distanceInKm ? 'Switch to m' : 'Switch to km',
                    color: colors.accentText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('pickerDistanceField'),
              controller: _distanceController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _errorText = null),
              style: AppText.metricCard,
            ),
          ],
        );
      case 'cumulative':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Target total reps',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('pickerRepTargetField'),
              controller: _repTargetController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _errorText = null),
              style: AppText.metricCard,
            ),
          ],
        );
      case 'weightReps':
      case 'repsOnly':
      case 'failure':
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reps / rep scheme',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('pickerRepsField'),
              controller: _repsController,
              onChanged: (_) => setState(() => _errorText = null),
              decoration: const InputDecoration(hintText: '10 or 8–12'),
              style: AppText.metricCard,
            ),
          ],
        );
    }
  }

  static (Set<String>, Set<String>) _settingExerciseIds(LibraryModel library) {
    final gymIds = <String>{};
    final homeIds = <String>{};
    for (final m in library.muscles) {
      for (final r in m.regions) {
        for (final p in r.gym) {
          gymIds.add(p.exerciseId);
        }
        for (final p in r.home) {
          homeIds.add(p.exerciseId);
        }
      }
    }
    return (gymIds, homeIds);
  }
}

class _LibraryExerciseRow extends StatelessWidget {
  final LibraryExercise exercise;
  final LibraryModel library;
  final VoidCallback onTap;
  final VoidCallback onPreview;

  const _LibraryExerciseRow({
    required this.exercise,
    required this.library,
    required this.onTap,
    required this.onPreview,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final primaryNames = [
      for (final id in exercise.primary) library.muscle(id)?.name ?? id,
    ];

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: InkWell(
        key: ValueKey('picker-lib-${exercise.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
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
                    Text(
                      [
                        if (exercise.equipment.isNotEmpty) exercise.equipment,
                        if (primaryNames.isNotEmpty) primaryNames.join(', '),
                        if (exercise.timed) 'Timed',
                      ].join(' · '),
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('picker-preview-${exercise.id}'),
                tooltip: 'Form & steps for ${exercise.name}',
                icon: const Icon(LucideIcons600.info, size: 18),
                color: colors.textMuted,
                onPressed: onPreview,
              ),
              Icon(
                LucideIcons600.chevronRight,
                size: 18,
                color: colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
