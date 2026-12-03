import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';
import 'package:path/path.dart' as p;

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/accent.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/day_app_bar.dart';
import '../../core/widgets/ledger.dart';
import '../../core/widgets/plate_token.dart';
import '../../data/models/milestone_token.dart';
import '../../services/token_export_service.dart';
import '../home/home_providers.dart';

/// Personal vault displaying earned Calibrated Foundry Plate tokens,
/// progress toward the next milestone, upcoming roadmap plates, and
/// export/share actions.
class MilestoneVaultScreen extends ConsumerStatefulWidget {
  const MilestoneVaultScreen({super.key});

  @override
  ConsumerState<MilestoneVaultScreen> createState() =>
      _MilestoneVaultScreenState();
}

class _MilestoneVaultScreenState extends ConsumerState<MilestoneVaultScreen> {
  bool _isExporting = false;

  Future<void> _shareLatest(EarnedMilestoneToken token) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    final exportService = ref.read(tokenExportServiceProvider);
    final brightness = Theme.of(context).brightness;
    try {
      final result = await exportService.shareToken(
        token,
        brightness: brightness,
      );
      if (!mounted) return;
      if (!result.openedShareSheet) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Share sheet unavailable — saved PNG to ${result.file.path}',
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not export token card')),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _showTokenDetail(EarnedMilestoneToken token) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TokenDetailSheet(token: token),
    );
  }

  @override
  Widget build(BuildContext context) {
    final collectionAsync = ref.watch(milestoneCollectionProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Milestone Vault')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(dashboardAnalyticsProvider);
          ref.invalidate(milestoneCollectionProvider);
          await ref.read(milestoneCollectionProvider.future);
        },
        child: collectionAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 36),
            children: [
              AppCard(
                flat: true,
                color: context.colors.surface,
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      'Could not load milestone vault',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () {
                        ref.invalidate(dashboardAnalyticsProvider);
                        ref.invalidate(milestoneCollectionProvider);
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          data: (state) => _VaultBody(
            state: state,
            isExporting: _isExporting,
            onShareLatest: _shareLatest,
            onTapToken: _showTokenDetail,
          ),
        ),
      ),
    );
  }
}

class _VaultBody extends StatelessWidget {
  final MilestoneCollectionState state;
  final bool isExporting;
  final ValueChanged<EarnedMilestoneToken> onShareLatest;
  final ValueChanged<EarnedMilestoneToken> onTapToken;

  const _VaultBody({
    required this.state,
    required this.isExporting,
    required this.onShareLatest,
    required this.onTapToken,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final highest = state.highestEarned;
    final earned = state.earnedTokens;
    final upcoming = upcomingMilestonesFor(state);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        _VaultHeroCard(state: state),
        const SizedBox(height: 14),
        AccentButton(
          icon: LucideIcons600.share2,
          label: 'Share latest token',
          onPressed: highest == null || isExporting
              ? null
              : () => onShareLatest(highest),
        ),
        const SizedBox(height: 24),
        ModuleHeader(
          'Earned',
          subtitle:
              '${earned.length} ${earned.length == 1 ? 'token' : 'tokens'} minted',
        ),
        const SizedBox(height: 12),
        if (earned.isEmpty)
          AppCard(
            flat: true,
            color: colors.surface,
            padding: const EdgeInsets.all(20),
            child: Text(
              'Complete your first workout to mint Collar Pin.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          )
        else
          _EarnedTokensGrid(tokens: earned, onTapToken: onTapToken),
        if (upcoming.isNotEmpty) ...[
          const SizedBox(height: 24),
          const ModuleHeader(
            'Upcoming',
            subtitle: 'Next Calibrated Foundry Plates',
          ),
          const SizedBox(height: 12),
          _UpcomingListCard(
            upcoming: upcoming,
            totalWorkouts: state.totalWorkouts,
          ),
        ],
      ],
    );
  }
}

/// The vault screen's single champagne element: highest earned plate (or next
/// target badge), total workouts logged, earned count, and champagne progress
/// bar toward the next milestone. Never contains coral.
class _VaultHeroCard extends StatelessWidget {
  final MilestoneCollectionState state;

  const _VaultHeroCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final highest = state.highestEarned;
    final nextSpec = isWorkoutMilestone(state.nextTarget)
        ? specForMilestone(state.nextTarget)
        : null;
    final progress = state.nextTarget == 0
        ? 0.0
        : (state.totalWorkouts / state.nextTarget).clamp(0.0, 1.0);

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (highest != null) ...[
                      MicroLabel('Highest plate', color: colors.textMuted),
                      const SizedBox(height: 4),
                      Text(
                        highest.spec.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleLarge,
                      ),
                    ] else ...[
                      StatusBadge(
                        '${state.nextTarget} ${state.nextTarget == 1 ? 'workout' : 'workouts'}',
                        icon: LucideIcons600.award,
                        foreground: colors.tertiary,
                        background: colors.tertiaryContainer,
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${state.totalWorkouts}', style: AppText.metricHero),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            state.totalWorkouts == 1
                                ? 'workout logged'
                                : 'workouts logged',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (highest != null) ...[
                const SizedBox(width: 14),
                PlateTokenGraphic(
                  spec: highest.spec,
                  size: 76,
                  unlocked: true,
                  useChampagneAccent: true,
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              color: colors.tertiary,
              backgroundColor: colors.track,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  nextSpec != null
                      ? '${state.workoutsRemaining} to ${nextSpec.title} (${state.nextTarget})'
                      : '${state.workoutsRemaining} to go',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${state.earnedTokens.length} earned',
                style: textTheme.labelMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EarnedTokensGrid extends StatelessWidget {
  final List<EarnedMilestoneToken> tokens;
  final ValueChanged<EarnedMilestoneToken> onTapToken;

  const _EarnedTokensGrid({required this.tokens, required this.onTapToken});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600 ? 3 : 2;
        const spacing = 12.0;
        final rows = <Widget>[];
        for (var i = 0; i < tokens.length; i += columns) {
          final rowTokens = tokens.sublist(
            i,
            math.min(i + columns, tokens.length),
          );
          if (rows.isNotEmpty) {
            rows.add(const SizedBox(height: spacing));
          }
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < columns; c++) ...[
                    if (c > 0) const SizedBox(width: spacing),
                    Expanded(
                      child: c < rowTokens.length
                          ? _EarnedTokenCard(
                              token: rowTokens[c],
                              onTap: () => onTapToken(rowTokens[c]),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

class _EarnedTokenCard extends StatelessWidget {
  final EarnedMilestoneToken token;
  final VoidCallback onTap;

  const _EarnedTokenCard({required this.token, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final count = token.spec.milestoneCount;

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlateTokenGraphic(
            spec: token.spec,
            size: 72,
            unlocked: true,
            useChampagneAccent: false,
          ),
          const SizedBox(height: 10),
          Text(
            token.spec.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            '$count ${count == 1 ? 'workout' : 'workouts'}',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            shortDateLabel(token.unlockedAt),
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _UpcomingListCard extends StatelessWidget {
  final List<MilestoneTokenSpec> upcoming;
  final int totalWorkouts;

  const _UpcomingListCard({
    required this.upcoming,
    required this.totalWorkouts,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: [
          for (var i = 0; i < upcoming.length; i++) ...[
            if (i > 0) Divider(height: 24, color: colors.divider),
            Row(
              children: [
                PlateTokenGraphic(
                  spec: upcoming[i],
                  size: 56,
                  unlocked: false,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(upcoming[i].title, style: textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        upcoming[i].subtitle,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Builder(
                        builder: (_) {
                          final remaining = math.max(
                            0,
                            upcoming[i].milestoneCount - totalWorkouts,
                          );
                          return Text(
                            '$remaining ${remaining == 1 ? 'workout' : 'workouts'} to go',
                            style: textTheme.labelMedium?.copyWith(
                              color: colors.textMuted,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  upcoming[i].stampLabel,
                  style: AppText.metricTable.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Modal bottom sheet showing full foundry metadata and export/share actions
/// for an earned milestone token.
///
/// Uses neutral [FilledButton] + [OutlinedButton] (never [AccentButton]) so
/// the underlying vault screen keeps at most one enabled coral main action.
class TokenDetailSheet extends ConsumerStatefulWidget {
  final EarnedMilestoneToken token;

  const TokenDetailSheet({super.key, required this.token});

  @override
  ConsumerState<TokenDetailSheet> createState() => _TokenDetailSheetState();
}

class _TokenDetailSheetState extends ConsumerState<TokenDetailSheet> {
  bool _isWorking = false;

  Future<void> _shareCard() async {
    if (_isWorking) return;
    setState(() => _isWorking = true);
    final exportService = ref.read(tokenExportServiceProvider);
    final brightness = Theme.of(context).brightness;
    try {
      final result = await exportService.shareToken(
        widget.token,
        brightness: brightness,
      );
      if (!mounted) return;
      if (!result.openedShareSheet) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Share sheet unavailable — saved PNG to ${result.file.path}',
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not export token card')),
      );
    } finally {
      if (mounted) {
        setState(() => _isWorking = false);
      }
    }
  }

  Future<void> _savePng() async {
    if (_isWorking) return;
    setState(() => _isWorking = true);
    final exportService = ref.read(tokenExportServiceProvider);
    final brightness = Theme.of(context).brightness;
    try {
      final file = await exportService.exportPng(
        widget.token,
        brightness: brightness,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved token card to ${p.basename(file.path)}'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not export token card')),
      );
    } finally {
      if (mounted) {
        setState(() => _isWorking = false);
      }
    }
  }

  static String _tierLabel(MilestoneTier tier) => switch (tier) {
    MilestoneTier.entry => 'Entry',
    MilestoneTier.foundation => 'Foundation',
    MilestoneTier.veteran => 'Veteran',
    MilestoneTier.centurion => 'Centurion',
    MilestoneTier.master => 'Master',
  };

  static String _formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final spec = widget.token.spec;
    final unlocked = widget.token.unlockedAt;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: PlateTokenGraphic(
                spec: spec,
                size: 132,
                unlocked: true,
                useChampagneAccent: false,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              spec.title,
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              spec.subtitle,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 18),
            AppCard(
              flat: true,
              color: colors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                children: [
                  _MetadataRow(
                    label: 'Code',
                    value: spec.code,
                    monoValue: true,
                  ),
                  Divider(height: 20, color: colors.divider),
                  _MetadataRow(
                    label: 'Tier',
                    value: _tierLabel(spec.tier),
                    monoValue: false,
                  ),
                  Divider(height: 20, color: colors.divider),
                  _MetadataRow(
                    label: 'Workouts at unlock',
                    value: '${widget.token.workoutCountAtUnlock}',
                    monoValue: true,
                  ),
                  Divider(height: 20, color: colors.divider),
                  _MetadataRow(
                    label: 'Unlocked',
                    value: _formatIsoDate(unlocked),
                    secondaryText: shortDateLabel(unlocked),
                    monoValue: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, constraints) {
                final shareBtn = FilledButton.icon(
                  onPressed: _isWorking ? null : _shareCard,
                  icon: const Icon(LucideIcons600.share2, size: 18),
                  label: const Text(
                    'Share card',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
                final saveBtn = OutlinedButton.icon(
                  onPressed: _isWorking ? null : _savePng,
                  icon: const Icon(LucideIcons600.download, size: 18),
                  label: const Text(
                    'Save PNG',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
                if (constraints.maxWidth < 300) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      shareBtn,
                      const SizedBox(height: 10),
                      saveBtn,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: shareBtn),
                    const SizedBox(width: 12),
                    Expanded(child: saveBtn),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  final String label;
  final String value;
  final String? secondaryText;
  final bool monoValue;

  const _MetadataRow({
    required this.label,
    required this.value,
    this.secondaryText,
    required this.monoValue,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final valueStyle = monoValue
        ? AppText.metricTable.copyWith(color: colors.textPrimary)
        : textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500);

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ),
        const SizedBox(width: 12),
        if (secondaryText != null) ...[
          Text(
            secondaryText!,
            style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
          ),
          const SizedBox(width: 8),
        ],
        Text(value, style: valueStyle),
      ],
    );
  }
}
