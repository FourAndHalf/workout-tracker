import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/ledger.dart';
import '../crew_providers.dart';

/// Quiet Home-screen module linking to the dedicated `/crew` screen.
/// Deliberately avoids coral `AccentButton` so Home keeps its single main action.
class HomeCrewCard extends ConsumerStatefulWidget {
  const HomeCrewCard({super.key});

  @override
  ConsumerState<HomeCrewCard> createState() => _HomeCrewCardState();
}

class _HomeCrewCardState extends ConsumerState<HomeCrewCard> {
  bool _pressed = false;

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${time.month}/${time.day}';
  }

  @override
  Widget build(BuildContext context) {
    final crew = ref.watch(crewProvider);
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final group = crew.selectedGroup;
    final latest = crew.activities.isEmpty ? null : crew.activities.first;

    final String subtitle;
    if (group == null) {
      subtitle = 'Share workouts with friends using an invite code';
    } else if (latest != null) {
      subtitle =
          '${latest.displayName} finished ${latest.dayName} · ${_relativeTime(latest.finishedAt)}';
    } else {
      final count = crew.members.length;
      subtitle = count <= 1
          ? 'Share code ${group.formattedCode} to invite friends'
          : '$count members · ready for this week';
    }

    final badges = <Widget>[
      if (crew.groups.length > 1)
        StatusBadge(
          '${crew.groups.length} groups',
          foreground: colors.textSecondary,
          background: colors.surface,
        ),
      if (crew.pendingSyncCount > 0)
        StatusBadge(
          '${crew.pendingSyncCount} queued',
          icon: LucideIcons600.cloudUpload,
          foreground: colors.warning,
          background: colors.warningContainer,
        )
      else if (group != null && crew.isOffline && crew.isShowingCachedData)
        StatusBadge(
          'Cached',
          icon: LucideIcons600.wifiOff,
          foreground: colors.warning,
          background: colors.warningContainer,
        ),
    ];

    final title = group?.name ?? 'Training Crew';

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      child: AnimatedScale(
        scale: _pressed && !reduceMotion ? 0.985 : 1.0,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () {
            HapticFeedback.selectionClick();
            context.push('/crew');
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.border),
                    ),
                    child: Icon(
                      LucideIcons600.users,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleMedium,
                            ),
                            ...badges.take(2),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons600.chevronRight,
                    size: 18,
                    color: colors.textMuted,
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
