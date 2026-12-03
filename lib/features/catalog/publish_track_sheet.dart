import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/accent.dart';
import '../../data/models/marketplace_model.dart';
import '../../data/models/program_model.dart';
import '../../data/repositories/crew_cache_repository.dart';
import '../../main.dart';
import '../../services/crew_sync_service.dart' show crewDisplayNamePrefKey;
import '../../services/marketplace_service.dart';
import 'catalog_providers.dart';

/// Opens the modal bottom sheet to publish a custom track (`sourceType == 'custom'`)
/// or publish a new version (`v(N + 1)`) of an already-published custom track.
Future<MarketplacePublishResult?> showPublishTrackSheet(
  BuildContext context,
  WidgetRef ref,
  ProgramModel track,
) async {
  if (track.sourceType != 'custom') {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Only custom tracks can be published to the marketplace.',
            ),
          ),
        );
    }
    return null;
  }

  final repo = ref.read(marketplaceRepositoryProvider);
  final currentUid = repo.currentUserId;
  final isUpdate =
      track.marketplaceTrackId != null && track.marketplaceTrackId!.isNotEmpty;
  if (isUpdate &&
      track.authorUserId != null &&
      currentUid != null &&
      track.authorUserId != currentUid) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Only the original author can publish updates to this track.',
            ),
          ),
        );
    }
    return null;
  }

  final prefs = await safeSharedPreferences();
  final initialAuthor = prefs?.getString(crewDisplayNamePrefKey) ?? '';

  if (!context.mounted) return null;
  final result = await showModalBottomSheet<MarketplacePublishResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _PublishTrackSheet(
      track: track,
      initialAuthorName: initialAuthor,
    ),
  );

  if (result != null && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Published "${result.track.title}" v${result.track.latestVersion} to Community Marketplace.',
          ),
        ),
      );
  }
  return result;
}

class _PublishTrackSheet extends ConsumerStatefulWidget {
  final ProgramModel track;
  final String initialAuthorName;

  const _PublishTrackSheet({
    required this.track,
    required this.initialAuthorName,
  });

  @override
  ConsumerState<_PublishTrackSheet> createState() => _PublishTrackSheetState();
}

class _PublishTrackSheetState extends ConsumerState<_PublishTrackSheet> {
  late final TextEditingController _authorController;
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _tagsController;
  late final TextEditingController _changelogController;

  late String _setting;
  late String _level;
  bool _submitting = false;
  String? _error;

  bool get _isUpdate =>
      widget.track.marketplaceTrackId != null &&
      widget.track.marketplaceTrackId!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _authorController = TextEditingController(text: widget.initialAuthorName);
    _titleController = TextEditingController(text: widget.track.programName);
    _descriptionController = TextEditingController(
      text: widget.track.description ?? '',
    );
    _tagsController = TextEditingController();
    _changelogController = TextEditingController(
      text: _isUpdate ? '' : 'Initial release',
    );
    _setting = normalizeMarketplaceSetting(widget.track.setting) ?? 'gym';
    _level =
        normalizeMarketplaceLevel(widget.track.level) ?? 'Intermediate';
  }

  @override
  void dispose() {
    _authorController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _tagsController.dispose();
    _changelogController.dispose();
    super.dispose();
  }

  List<String> _parseTags() {
    final raw = _tagsController.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    return raw;
  }

  String? _validateInputs() {
    if (!_isUpdate) {
      final author = _authorController.text.trim();
      if (author.isEmpty || author.length > 40) {
        return 'Author display name must be between 1 and 40 characters.';
      }
    }
    final title = _titleController.text.trim();
    if (title.length < 2 || title.length > 80) {
      return 'Title must be between 2 and 80 characters.';
    }
    if (_descriptionController.text.trim().length > 1000) {
      return 'Description must be 1000 characters or fewer.';
    }
    final tags = _parseTags();
    if (tags.length > 10) {
      return 'Use at most 10 comma-separated tags.';
    }
    if (_changelogController.text.trim().length > 500) {
      return 'Changelog must be 500 characters or fewer.';
    }
    final structureErrors = widget.track.validateTrack();
    if (structureErrors.isNotEmpty) {
      return structureErrors.first;
    }
    return null;
  }

  Future<void> _submit() async {
    final validationError = _validateInputs();
    if (validationError != null) {
      setState(() => _error = validationError);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();
    final author = _authorController.text.trim();
    final tags = _parseTags();
    final changelog = _changelogController.text.trim();

    try {
      final programRepo = ref.read(programRepositoryProvider);
      final marketplaceRepo = ref.read(marketplaceRepositoryProvider);

      // Sync chosen metadata onto local custom track before publishing so
      // setting, level, title, and description match the Marketplace listing.
      final latestLocal =
          await programRepo.getSavedTrackById(widget.track.programId) ??
          widget.track;
      final preparedLocal = latestLocal.copyWith(
        programName: title,
        description: description,
        setting: _setting,
        level: _level,
      );
      await programRepo.saveCustomTrack(
        preparedLocal,
        bumpVersionIfExists: false,
      );

      final published = _isUpdate
          ? await marketplaceRepo.publishNewVersion(
              localProgramId: preparedLocal.programId,
              title: title,
              description: description,
              tags: tags,
              changelog: changelog,
            )
          : await marketplaceRepo.publishCustomTrack(
              localProgramId: preparedLocal.programId,
              authorDisplayName: author,
              title: title,
              description: description,
              tags: tags,
              changelog: changelog.isEmpty ? 'Initial release' : changelog,
            );

      if (author.isNotEmpty) {
        final prefs = await safeSharedPreferences();
        await prefs?.setString(crewDisplayNamePrefKey, author);
      }

      invalidateCatalogAndProgramProviders(ref);
      ref.invalidate(communityTracksProvider);
      ref.invalidate(
        catalogTrackDetailProvider((
          source: 'community',
          trackId: published.remoteResult.track.id,
        )),
      );

      HapticFeedback.lightImpact();
      if (!mounted) return;
      Navigator.of(context).pop(published.remoteResult);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = friendlyMarketplaceError(
          error,
          action: _isUpdate ? 'publish update' : 'publish track',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final nextVersion = (widget.track.marketplaceVersion ?? 1) + 1;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MicroLabel(
              _isUpdate
                  ? 'Community Marketplace · Version $nextVersion'
                  : 'Community Marketplace',
            ),
            const SizedBox(height: 6),
            Text(
              _isUpdate ? 'Publish update' : 'Publish custom track',
              style: textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              _isUpdate
                  ? 'Upload an updated snapshot of your track. Existing athletes keep their progress and can choose when to update.'
                  : 'Share your custom workout track with the community.',
              style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 16),
            if (!_isUpdate) ...[
              TextField(
                key: const Key('publish-author-field'),
                controller: _authorController,
                enabled: !_submitting,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Author display name',
                  hintText: 'Your name or handle (1–40 chars)',
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('publish-title-field'),
              controller: _titleController,
              enabled: !_submitting,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Track title',
                hintText: '2–80 characters',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('publish-description-field'),
              controller: _descriptionController,
              enabled: !_submitting,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Goals, equipment, and who this track is for',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Setting',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in const [
                  ('gym', 'Gym'),
                  ('home', 'Home'),
                  ('both', 'Both'),
                ])
                  AccentChip(
                    key: ValueKey('publish-setting-${option.$1}'),
                    label: option.$2,
                    dense: true,
                    selected: _setting == option.$1,
                    onTap: _submitting
                        ? () {}
                        : () => setState(() => _setting = option.$1),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Level',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final level in const [
                  'Beginner',
                  'Intermediate',
                  'Advanced',
                ])
                  AccentChip(
                    key: ValueKey('publish-level-$level'),
                    label: level,
                    dense: true,
                    selected: _level == level,
                    onTap: _submitting
                        ? () {}
                        : () => setState(() => _level = level),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('publish-tags-field'),
              controller: _tagsController,
              enabled: !_submitting,
              textInputAction: _isUpdate
                  ? TextInputAction.next
                  : TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Tags (comma-separated, max 10)',
                hintText: 'hypertrophy, upper-lower, 4-day',
              ),
            ),
            if (_isUpdate) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('publish-changelog-field'),
                controller: _changelogController,
                enabled: !_submitting,
                maxLines: 2,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'What changed in this version',
                  hintText: 'Updated accessory volume and rest timers',
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('publish-error-banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons600.circleAlert,
                      size: 16,
                      color: colors.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            AccentButton(
              key: const Key('publish-submit-button'),
              icon: _isUpdate ? LucideIcons600.upload : LucideIcons600.globe,
              label: _submitting
                  ? 'Publishing...'
                  : (_isUpdate ? 'Publish v$nextVersion' : 'Publish track'),
              onPressed: _submitting ? null : _submit,
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _submitting ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
