import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/accent.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/ledger.dart';
import '../../core/widgets/plate_token.dart';
import '../../data/models/crew_model.dart';
import '../../data/models/milestone_token.dart';
import '../../data/repositories/workout_repository.dart' show formatDistance;
import '../../services/crew_service.dart' show friendlyCrewError;
import '../home/widgets/dashboard_stats.dart' show compactKg;
import 'crew_providers.dart';

/// Dedicated `/crew` screen for Async Friends Groups.
/// Supports multiple groups, anonymous sessions, offline outbox status, and
/// routine-agnostic weekly consistency + workout feed.
class CrewScreen extends ConsumerWidget {
  const CrewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(crewProvider);
    final notifier = ref.read(crewProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Training Crew'),
        actions: [
          if (state.selectedGroup != null)
            IconButton(
              tooltip: 'Group settings',
              icon: const Icon(LucideIcons600.ellipsisVertical),
              onPressed: () => _showGroupSettingsSheet(context, ref),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => notifier.load(flushOutbox: true),
        child: state.isLoading
            ? const Center(child: CircularProgressIndicator())
            : state.groups.isEmpty
            ? _EmptyCrewView(
                state: state,
                onCreate: () => _showCreateGroupSheet(context, ref),
                onJoin: () => _showJoinGroupSheet(context, ref),
              )
            : _ActiveCrewView(
                state: state,
                onSelectGroup: (id) {
                  HapticFeedback.selectionClick();
                  notifier.selectGroup(id);
                },
                onCreate: () => _showCreateGroupSheet(context, ref),
                onJoin: () => _showJoinGroupSheet(context, ref),
                onCopyCode: (group) => _copyInviteCode(context, group),
                onReact: (activityId, emoji) {
                  HapticFeedback.selectionClick();
                  notifier.toggleReaction(activityId, emoji);
                },
              ),
      ),
    );
  }

  Future<void> _copyInviteCode(BuildContext context, CrewGroup group) async {
    await Clipboard.setData(ClipboardData(text: group.formattedCode));
    HapticFeedback.lightImpact();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Invite code ${group.formattedCode} copied — share it with friends',
        ),
      ),
    );
  }

  Future<void> _showCreateGroupSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final state = ref.read(crewProvider);
    final created = await showModalBottomSheet<CrewGroup>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CreateGroupSheet(initialDisplayName: state.displayName),
    );
    if (created != null && context.mounted) {
      await _copyInviteCode(context, created);
    }
  }

  Future<void> _showJoinGroupSheet(BuildContext context, WidgetRef ref) async {
    final state = ref.read(crewProvider);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _JoinGroupSheet(initialDisplayName: state.displayName),
    );
  }

  Future<void> _showEditDisplayNameDialog(
    BuildContext context,
    WidgetRef ref, {
    required String currentName,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final nextName = await showDialog<String>(
      context: context,
      builder: (_) => _EditDisplayNameDialog(initialName: currentName),
    );
    if (nextName == null) return;

    try {
      await ref.read(crewProvider.notifier).updateDisplayName(nextName);
      HapticFeedback.lightImpact();
      messenger.showSnackBar(
        const SnackBar(content: Text('Display name updated')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            friendlyCrewError(e, action: 'update your display name'),
          ),
        ),
      );
    }
  }

  Future<void> _showGroupSettingsSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final state = ref.read(crewProvider);
    final group = state.selectedGroup;
    if (group == null) return;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        final textTheme = Theme.of(sheetContext).textTheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(group.name, style: textTheme.titleLarge),
                const SizedBox(height: 2),
                Text(
                  'Code ${group.formattedCode} · ${state.members.length} ${state.members.length == 1 ? 'member' : 'members'}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons600.copy),
                  title: const Text('Copy invite code'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _copyInviteCode(context, group);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons600.pencil),
                  title: const Text('Edit display name'),
                  subtitle: state.displayName.isNotEmpty
                      ? Text(state.displayName)
                      : null,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showEditDisplayNameDialog(
                      context,
                      ref,
                      currentName: state.displayName,
                    );
                  },
                ),
                if (state.isSelectedGroupOwner)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons600.refreshCw),
                    title: const Text('Regenerate invite code'),
                    subtitle: const Text('Old code stops working for new joins'),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      try {
                        final newCode = await ref
                            .read(crewProvider.notifier)
                            .rotateInviteCode();
                        if (newCode != null) {
                          HapticFeedback.lightImpact();
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'New invite code: ${formatInviteCode(newCode)}',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              friendlyCrewError(
                                e,
                                action: 'rotate the invite code',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(LucideIcons600.logOut, color: colors.error),
                  title: Text(
                    'Leave group',
                    style: TextStyle(color: colors.error),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: Text('Leave ${group.name}?'),
                        content: const Text(
                          'Your local workout history stays untouched. You can rejoin later with the invite code.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.error,
                            ),
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('Leave'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      if (!context.mounted) return;
                      try {
                        await ref
                            .read(crewProvider.notifier)
                            .leaveSelectedGroup();
                      } catch (e) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              friendlyCrewError(e, action: 'leave this group'),
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EmptyCrewView extends StatelessWidget {
  final CrewState state;
  final VoidCallback onCreate;
  final VoidCallback onJoin;

  const _EmptyCrewView({
    required this.state,
    required this.onCreate,
    required this.onJoin,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        AppCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.border),
                  ),
                  child: Icon(
                    LucideIcons600.users,
                    size: 22,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Train with friends, on your own schedule',
                style: textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Create a private crew or join with a 6-character code. Everyone follows their own routine and shares finished sessions automatically—even when logged offline.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              AccentButton(label: 'Create a group', onPressed: onCreate),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: onJoin,
                child: const Text('Join with invite code'),
              ),
              if (state.isOffline) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.warningContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons600.wifiOff,
                        size: 16,
                        color: colors.warning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "You're offline. Connect to the internet to create or join a crew.",
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.warning,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (state.errorMessage != null) ...[
                const SizedBox(height: 16),
                Container(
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
                        LucideIcons600.cloudOff,
                        size: 16,
                        color: colors.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.errorMessage!,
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
              if (!state.isConfigured) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: colors.border),
                  ),
                  child: Text(
                    'Cloud sync is waiting for your Supabase project URL and publishable key (--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...).',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ActiveCrewView extends StatelessWidget {
  final CrewState state;
  final ValueChanged<String> onSelectGroup;
  final VoidCallback onCreate;
  final VoidCallback onJoin;
  final ValueChanged<CrewGroup> onCopyCode;
  final void Function(String activityId, String emoji) onReact;

  const _ActiveCrewView({
    required this.state,
    required this.onSelectGroup,
    required this.onCreate,
    required this.onJoin,
    required this.onCopyCode,
    required this.onReact,
  });

  @override
  Widget build(BuildContext context) {
    final group = state.selectedGroup!;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final standings = computeWeeklyStandings(
      members: state.members,
      activities: state.activities,
      now: DateTime.now(),
      currentUserId: state.currentUserId,
      currentUserTotalWorkouts: state.localTotalWorkouts,
      currentUserMilestones: state.localEarnedMilestones,
    );
    final firstUnlockIndex = state.activities.indexWhere(
      (a) => a.unlockedMilestone != null && isWorkoutMilestone(a.unlockedMilestone!),
    );
    final showBanner = state.pendingSyncCount > 0 || state.isOffline;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
      children: [
        // Multi-group horizontal switcher + quick Join/New pills (44px tap targets).
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final g in state.groups) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelectGroup(g.id),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Center(
                      child: AccentChip(
                        key: ValueKey('crew-chip-${g.id}'),
                        label: g.name,
                        dense: true,
                        selected: g.id == group.id,
                        onTap: () => onSelectGroup(g.id),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              _CrewActionPill(
                key: const ValueKey('crew-join-chip'),
                icon: LucideIcons600.keyRound,
                label: 'Join',
                onTap: onJoin,
              ),
              const SizedBox(width: 8),
              _CrewActionPill(
                key: const ValueKey('crew-create-chip'),
                icon: LucideIcons600.plus,
                label: 'New',
                onTap: onCreate,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        AnimatedSize(
          duration: animDuration,
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: showBanner
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SyncStatusBanner(state: state),
                )
              : const SizedBox.shrink(),
        ),
        AnimatedSwitcher(
          duration: animDuration,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeOut,
          child: KeyedSubtree(
            key: ValueKey(group.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CrewHeaderCard(
                  group: group,
                  memberCount: state.members.length,
                  onCopyCode: () => onCopyCode(group),
                ),
                const SizedBox(height: 12),
                _WeeklyConsistencyCard(
                  standings: standings,
                  onTapMember: (standing) =>
                      _showMemberTokensSheet(context, standing),
                ),
                const SizedBox(height: 18),
                ModuleHeader(
                  'Recent activity',
                  subtitle: state.activities.isEmpty
                      ? 'Finished workouts from everyone appear here'
                      : '${state.activities.length} ${state.activities.length == 1 ? 'shared session' : 'shared sessions'}',
                ),
                const SizedBox(height: 10),
                if (state.activities.isEmpty)
                  AppCard(
                    child: Text(
                      'No workouts shared in ${group.name} yet. Finish any workout and it will post here automatically.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < state.activities.length; i++) ...[
                    _ActivityCard(
                      activity: state.activities[i],
                      currentUserId: state.currentUserId,
                      pendingReactionKeys: state.pendingReactionKeys,
                      highlightUnlockBadge: i == firstUnlockIndex,
                      onReact: (emoji) =>
                          onReact(state.activities[i].id, emoji),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showMemberTokensSheet(
    BuildContext context,
    WeeklyCrewStanding standing,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MemberTokensSheet(standing: standing),
    );
  }
}

class _CrewActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _CrewActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: label,
      child: _PressScale(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1.0,
            heightFactor: 1.0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: colors.raised,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: colors.textSecondary),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncStatusBanner extends StatelessWidget {
  final CrewState state;

  const _SyncStatusBanner({required this.state});

  String _countLabel(int count, String singular) =>
      '$count ${count == 1 ? singular : '${singular}s'}';

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${time.month}/${time.day}';
  }

  String _pendingSummary() {
    final workouts = state.pendingWorkoutCount;
    final reactions = state.pendingReactionCount;
    if (workouts > 0 && reactions > 0) {
      return '${_countLabel(workouts, 'workout')}, ${_countLabel(reactions, 'reaction')} queued — syncs automatically when online';
    }
    if (workouts > 0) {
      return '${_countLabel(workouts, 'workout')} queued — syncs automatically when online';
    }
    if (reactions > 0) {
      return '${_countLabel(reactions, 'reaction')} queued — syncs automatically when online';
    }
    return '${_countLabel(state.pendingSyncCount, 'change')} queued — syncs automatically when online';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isSyncingNow =
        state.isSyncing && !state.isOffline && state.pendingSyncCount > 0;

    final Color background;
    final Color foreground;
    final IconData icon;
    final String text;

    if (isSyncingNow) {
      background = colors.infoContainer;
      foreground = colors.info;
      icon = LucideIcons600.cloudUpload;
      text =
          'Syncing ${_countLabel(state.pendingSyncCount, 'queued change')}…';
    } else if (state.pendingSyncCount > 0) {
      background = colors.warningContainer;
      foreground = colors.warning;
      icon = state.isOffline
          ? LucideIcons600.wifiOff
          : LucideIcons600.cloudUpload;
      text = _pendingSummary();
    } else {
      background = colors.warningContainer;
      foreground = colors.warning;
      icon = LucideIcons600.wifiOff;
      text = state.lastSyncedAt != null
          ? 'Offline · cached ${_relativeTime(state.lastSyncedAt!)}'
          : 'Offline · showing cached crew';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CrewHeaderCard extends StatelessWidget {
  final CrewGroup group;
  final int memberCount;
  final VoidCallback onCopyCode;

  const _CrewHeaderCard({
    required this.group,
    required this.memberCount,
    required this.onCopyCode,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$memberCount ${memberCount == 1 ? 'member' : 'members'}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  group.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.headlineSmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: 'Copy invite code',
            child: Semantics(
              button: true,
              label: 'Copy invite code ${group.formattedCode}',
              child: _PressScale(
                onTap: onCopyCode,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    widthFactor: 1.0,
                    heightFactor: 1.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            group.formattedCode,
                            style: AppText.metricTable.copyWith(
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            LucideIcons600.copy,
                            size: 14,
                            color: colors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeeklyConsistencyCard extends StatelessWidget {
  final List<WeeklyCrewStanding> standings;
  final ValueChanged<WeeklyCrewStanding>? onTapMember;

  const _WeeklyConsistencyCard({
    required this.standings,
    this.onTapMember,
  });

  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final todayWeekday = DateTime.now().weekday;

    return AppCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 285;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ModuleHeader(
                'This week',
                subtitle: 'Consistency across everyone’s own routine',
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < standings.length; i++) ...[
                if (i > 0) Divider(height: 20, color: colors.divider),
                _buildTappableMemberRow(
                  standing: standings[i],
                  compact: compact,
                  todayWeekday: todayWeekday,
                  colors: colors,
                  textTheme: textTheme,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildTappableMemberRow({
    required WeeklyCrewStanding standing,
    required bool compact,
    required int todayWeekday,
    required AppColors colors,
    required TextTheme textTheme,
  }) {
    final highest = standing.highestMilestone;
    final highestSpec = highest != null && isWorkoutMilestone(highest)
        ? specForMilestone(highest)
        : null;
    final semanticsLabel = highestSpec != null
        ? '${standing.member.displayName}, ${standing.earnedMilestones.length} milestone tokens, highest ${highestSpec.title}'
        : standing.member.displayName;

    final row = compact
        ? _buildCompactMemberRow(
            standing,
            todayWeekday,
            colors,
            textTheme,
            highestSpec,
          )
        : _buildWideMemberRow(
            standing,
            todayWeekday,
            colors,
            textTheme,
            highestSpec,
          );

    return Semantics(
      button: onTapMember != null,
      label: semanticsLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('crew-member-row-${standing.member.userId}'),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTapMember == null ? null : () => onTapMember!(standing),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: row,
          ),
        ),
      ),
    );
  }

  Widget _buildWideMemberRow(
    WeeklyCrewStanding standing,
    int todayWeekday,
    AppColors colors,
    TextTheme textTheme,
    MilestoneTokenSpec? highestSpec,
  ) {
    return Row(
      children: [
        _MemberAvatar(initials: standing.member.initials),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                standing.member.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall,
              ),
              if (standing.latestStreak > 0 || highestSpec != null) ...[
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (standing.latestStreak > 0)
                      Text(
                        '${standing.latestStreak}d streak',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    if (highestSpec != null)
                      PlateTokenPill(
                        spec: highestSpec,
                        height: 22,
                        useChampagneAccent: false,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _WeekDotsRow(
          trainedWeekdays: standing.trainedWeekdays,
          todayWeekday: todayWeekday,
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 24,
          child: Text(
            '${standing.sessionsThisWeek}',
            textAlign: TextAlign.right,
            style: AppText.metricTable,
          ),
        ),
      ],
    );
  }

  Widget _buildCompactMemberRow(
    WeeklyCrewStanding standing,
    int todayWeekday,
    AppColors colors,
    TextTheme textTheme,
    MilestoneTokenSpec? highestSpec,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _MemberAvatar(initials: standing.member.initials),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    standing.member.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall,
                  ),
                  if (standing.latestStreak > 0)
                    Text(
                      '${standing.latestStreak}d streak',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            if (highestSpec != null) ...[
              const SizedBox(width: 6),
              PlateTokenPill(
                spec: highestSpec,
                height: 22,
                useChampagneAccent: false,
              ),
            ],
            const SizedBox(width: 6),
            SizedBox(
              width: 24,
              child: Text(
                '${standing.sessionsThisWeek}',
                textAlign: TextAlign.right,
                style: AppText.metricTable,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 42),
          child: _WeekDotsRow(
            trainedWeekdays: standing.trainedWeekdays,
            todayWeekday: todayWeekday,
          ),
        ),
      ],
    );
  }
}

class _MemberTokensSheet extends StatelessWidget {
  final WeeklyCrewStanding standing;

  const _MemberTokensSheet({required this.standing});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final specs = [
      for (final count in standing.earnedMilestones)
        if (isWorkoutMilestone(count)) specForMilestone(count),
    ];
    final plateWord = specs.length == 1 ? 'plate' : 'plates';
    final subtitle = standing.totalWorkouts > 0
        ? '${standing.totalWorkouts} workouts · ${specs.length} foundry $plateWord'
        : '${specs.length} foundry $plateWord';

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _MemberAvatar(initials: standing.member.initials),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          standing.member.displayName,
                          style: textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (specs.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: colors.border),
                  ),
                  child: Text(
                    'No milestone plates unlocked yet. Finish 1 workout to mint Collar Pin.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 420 ? 3 : 2;
                    final tileWidth =
                        (constraints.maxWidth - (columns - 1) * 10) / columns;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final spec in specs.reversed)
                          SizedBox(
                            width: tileWidth,
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                                border: Border.all(color: colors.border),
                              ),
                              child: Column(
                                children: [
                                  PlateTokenGraphic(
                                    spec: spec,
                                    size: 56,
                                    unlocked: true,
                                    useChampagneAccent: false,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    spec.title,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${spec.milestoneCount} ${spec.milestoneCount == 1 ? 'workout' : 'workouts'}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberAvatar extends StatelessWidget {
  final String initials;

  const _MemberAvatar({required this.initials});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.surface,
        shape: BoxShape.circle,
        border: Border.all(color: colors.border),
      ),
      child: Text(
        initials,
        style: AppText.metricDelta.copyWith(color: colors.textPrimary),
      ),
    );
  }
}

class _WeekDotsRow extends StatelessWidget {
  final Set<int> trainedWeekdays;
  final int todayWeekday;

  const _WeekDotsRow({
    required this.trainedWeekdays,
    required this.todayWeekday,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var day = 1; day <= 7; day++) ...[
          if (day > 1) const SizedBox(width: 4),
          _DayDot(
            label: _WeeklyConsistencyCard._dayLetters[day - 1],
            filled: trainedWeekdays.contains(day),
            isToday: day == todayWeekday,
          ),
        ],
      ],
    );
  }
}

class _DayDot extends StatelessWidget {
  final String label;
  final bool filled;
  final bool isToday;

  const _DayDot({
    required this.label,
    required this.filled,
    required this.isToday,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled ? colors.primary : colors.track,
        shape: BoxShape.circle,
        border: isToday && !filled
            ? Border.all(color: colors.accent, width: 1.25)
            : null,
      ),
      child: Text(
        label,
        style: AppText.metricDelta.copyWith(
          fontSize: 9,
          color: filled ? colors.onPrimary : colors.textMuted,
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  final CrewActivity activity;
  final String? currentUserId;
  final Set<String> pendingReactionKeys;
  final bool highlightUnlockBadge;
  final ValueChanged<String> onReact;

  const _ActivityCard({
    required this.activity,
    required this.currentUserId,
    required this.pendingReactionKeys,
    this.highlightUnlockBadge = false,
    required this.onReact,
  });

  static const _emojis = ['🔥', '💪', '👏'];

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${time.month}/${time.day}';
  }

  List<String> _metrics() {
    final items = <String>[];
    if (activity.durationMinutes > 0) {
      items.add('${activity.durationMinutes} min');
    }
    if (activity.distanceMeters > 0) {
      items.add(formatDistance(activity.distanceMeters));
    }
    if (activity.totalSets > 0) {
      items.add('${activity.totalSets} sets');
    }
    if (activity.totalVolumeKg > 0) {
      items.add(compactKg(activity.totalVolumeKg));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final metrics = _metrics();
    final unlockedCount = activity.unlockedMilestone;
    final unlockedSpec =
        unlockedCount != null && isWorkoutMilestone(unlockedCount)
        ? specForMilestone(unlockedCount)
        : null;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  activity.displayName,
                  style: textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                _relativeTime(activity.finishedAt),
                style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(activity.dayName, style: textTheme.titleMedium),
          if (activity.programName.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              activity.programName,
              style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ],
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              metrics.join(' · '),
              style: AppText.metricTable.copyWith(color: colors.textSecondary),
            ),
          ],
          if (unlockedSpec != null) ...[
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                'Unlocked · ${unlockedSpec.stampLabel} ${unlockedSpec.title}',
                icon: LucideIcons600.award,
                foreground: highlightUnlockBadge
                    ? colors.tertiary
                    : colors.textSecondary,
                background: highlightUnlockBadge
                    ? colors.tertiaryContainer
                    : colors.surface,
              ),
            ),
          ],
          if (activity.topLiftSummary != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'Top lift · ${activity.topLiftSummary!}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppText.family,
                        fontSize: 12,
                        height: 16 / 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ).copyWith(color: colors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final emoji in _emojis)
                _ReactionPill(
                  activityId: activity.id,
                  emoji: emoji,
                  count: activity.reactionCount(emoji),
                  selected: activity.hasReacted(emoji, currentUserId),
                  isPending: pendingReactionKeys.contains(
                    crewReactionKey(activity.id, emoji),
                  ),
                  onTap: () => onReact(emoji),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReactionPill extends StatelessWidget {
  final String activityId;
  final String emoji;
  final int count;
  final bool selected;
  final bool isPending;
  final VoidCallback onTap;

  const _ReactionPill({
    required this.activityId,
    required this.emoji,
    required this.count,
    required this.selected,
    required this.isPending,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final semanticLabel = isPending
        ? '$emoji reaction, $count, queued to sync'
        : '$emoji reaction, $count';

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: _PressScale(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1.0,
            child: AnimatedContainer(
              height: 32,
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: selected ? colors.primary : colors.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected ? colors.primary : colors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 13)),
                  if (count > 0) ...[
                    const SizedBox(width: 5),
                    Text(
                      '$count',
                      style: AppText.metricDelta.copyWith(
                        color: selected ? colors.onPrimary : colors.textPrimary,
                      ),
                    ),
                  ],
                  if (isPending) ...[
                    const SizedBox(width: 5),
                    Container(
                      key: ValueKey('reaction-pending-$activityId-$emoji'),
                      width: selected ? 7 : 5,
                      height: selected ? 7 : 5,
                      decoration: BoxDecoration(
                        color: colors.warning,
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(color: colors.surface, width: 1)
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Immediate pointer-down scale feedback (Apple fluid response rule),
/// automatically disabled when reduced motion is enabled.
class _PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _PressScale({required this.child, required this.onTap});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: _pressed && !reduceMotion ? 0.96 : 1.0,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 100),
      curve: Curves.easeOut,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: widget.child,
      ),
    );
  }
}

class _CreateGroupSheet extends ConsumerStatefulWidget {
  final String initialDisplayName;

  const _CreateGroupSheet({required this.initialDisplayName});

  @override
  ConsumerState<_CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends ConsumerState<_CreateGroupSheet> {
  late final TextEditingController _groupController;
  late final TextEditingController _nameController;
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _groupController = TextEditingController();
    _nameController = TextEditingController(text: widget.initialDisplayName);
  }

  @override
  void dispose() {
    _groupController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final groupName = _groupController.text.trim();
    final displayName = _nameController.text.trim();
    if (groupName.isEmpty || displayName.isEmpty) {
      setState(() => _error = 'Enter both a group name and name.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final created = await ref
          .read(crewProvider.notifier)
          .createGroup(name: groupName, displayName: displayName);
      HapticFeedback.lightImpact();
      if (mounted) {
        Navigator.pop(context, created);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = friendlyCrewError(e, action: 'create a group');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Create a group', style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'You’ll get a 6-character code to send to your friends.',
              style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _groupController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Group name',
                hintText: 'e.g. Morning Lifters',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_submitting) _submit();
              },
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: 'Your display name',
                hintText: 'How friends see you',
                counterText: '',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Create & copy code'),
            ),
          ],
        ),
      ),
    );
  }
}

class _JoinGroupSheet extends ConsumerStatefulWidget {
  final String initialDisplayName;

  const _JoinGroupSheet({required this.initialDisplayName});

  @override
  ConsumerState<_JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends ConsumerState<_JoinGroupSheet> {
  late final TextEditingController _codeController;
  late final TextEditingController _nameController;
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController();
    _nameController = TextEditingController(text: widget.initialDisplayName);
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = normalizeInviteCode(_codeController.text);
    final displayName = _nameController.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter a 6-character invite code.');
      return;
    }
    if (displayName.isEmpty) {
      setState(() => _error = 'Enter your display name.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(crewProvider.notifier)
          .joinGroup(inviteCode: code, displayName: displayName);
      HapticFeedback.lightImpact();
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = friendlyCrewError(e, action: 'join this group');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Join with invite code', style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Everyone keeps their own workout plan and shares progress here.',
              style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.next,
              style: AppText.metricCard.copyWith(letterSpacing: 2),
              decoration: const InputDecoration(
                labelText: 'Invite code',
                hintText: 'K7M-4QP',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_submitting) _submit();
              },
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: 'Your display name',
                hintText: 'How friends see you',
                counterText: '',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Join group'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditDisplayNameDialog extends StatefulWidget {
  final String initialName;

  const _EditDisplayNameDialog({required this.initialName});

  @override
  State<_EditDisplayNameDialog> createState() => _EditDisplayNameDialogState();
}

class _EditDisplayNameDialogState extends State<_EditDisplayNameDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Edit display name'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            maxLength: 30,
            decoration: const InputDecoration(
              labelText: 'Display name',
              hintText: 'How friends see you',
              counterText: '',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final trimmed = _controller.text.trim();
            if (trimmed.isEmpty) {
              setState(() => _error = 'Enter your display name.');
              return;
            }
            Navigator.pop(context, trimmed);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
