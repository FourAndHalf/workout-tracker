import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/models/crew_model.dart';
import '../data/models/milestone_token.dart';

/// Build-time Supabase configuration passed via `--dart-define`:
/// ```bash
/// flutter run \
///   --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
///   --dart-define=SUPABASE_ANON_KEY=<publishable-key>
/// ```
abstract final class CrewConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const _publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static String get supabaseAnonKey =>
      _anonKey.isNotEmpty ? _anonKey : _publishableKey;

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}

class CrewException implements Exception {
  final String message;
  const CrewException(this.message);

  @override
  String toString() => message;
}

class CrewNotConfiguredException extends CrewException {
  const CrewNotConfiguredException()
    : super(
        'Cloud groups are not configured in this build. '
        'Add SUPABASE_URL and SUPABASE_ANON_KEY to connect.',
      );
}

class CrewOfflineException extends CrewException {
  const CrewOfflineException([
    super.message = 'You are offline. Connect to the internet and try again.',
  ]);
}

/// Returns `true` when [error] represents a connectivity loss or network
/// timeout rather than a validation or server rejection.
bool isOfflineCrewError(Object error) {
  if (error is CrewOfflineException) return true;
  if (error is SocketException || error is TimeoutException) return true;
  if (error is AuthRetryableFetchException) {
    final code = error.statusCode?.trim() ?? '';
    return code.isEmpty;
  }
  if (error.runtimeType.toString() == 'ClientException') return true;

  final text = error.toString().toLowerCase();
  return text.contains('device is offline') ||
      text.contains('you are offline') ||
      text.contains('failed host lookup') ||
      text.contains('network is unreachable') ||
      text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('connection refused') ||
      text.contains('connection reset') ||
      text.contains('connection closed') ||
      text.contains('software caused connection abort') ||
      text.contains('no address associated with hostname') ||
      text.contains('timed out');
}

/// Maps transport, auth, and Postgres errors into calm, plain-language copy
/// without leaking raw stack traces or JSON payloads.
String friendlyCrewError(
  Object error, {
  String action = 'complete this action',
}) {
  if (isOfflineCrewError(error)) {
    return "You're offline. Connect to the internet to $action.";
  }
  if (error is CrewException) {
    return error.message;
  }
  if (error is PostgrestException) {
    final msg = error.message.trim();
    final lower = msg.toLowerCase();
    if (lower.contains('group not found for invite code')) {
      return 'No group matches that invite code.';
    }
    if (lower.contains('this group is full')) {
      return 'This group is already full.';
    }
    if (lower.contains('only the group owner')) {
      return 'Only the group owner can rotate the invite code.';
    }
    if (error.code == '42501') {
      return 'You do not have permission for this group.';
    }
    return "Couldn't $action right now. Please try again.";
  }
  if (error is AuthException) {
    return "Couldn't verify your session right now. Please try again.";
  }
  return "Couldn't $action right now. Please try again.";
}

/// Transport contract for Async Friends Groups (Training Crew).
/// Swappable between [SupabaseCrewService], [UnconfiguredCrewService], and
/// [InMemoryCrewService] (for tests).
abstract class CrewService {
  bool get isConfigured;
  String? get currentUserId;

  Future<String> ensureSignedIn();
  Future<CrewGroup> createGroup({
    required String name,
    required String displayName,
  });
  Future<CrewGroup> joinGroup({
    required String inviteCode,
    required String displayName,
  });
  Future<List<CrewGroup>> listMyGroups();
  Future<List<CrewMember>> fetchMembers(String groupId);
  Future<List<CrewActivity>> fetchFeed(String groupId, {int limit = 40});
  Future<void> publishActivity({
    required String groupId,
    required String displayName,
    required WorkoutActivityPayload payload,
  });
  Future<void> syncMemberMilestones({
    required String groupId,
    required int totalWorkouts,
    required List<int> earnedMilestones,
  });
  Future<void> setReaction({
    required String activityId,
    required String emoji,
    required bool present,
  });
  Future<void> toggleReaction({
    required String activityId,
    required String emoji,
  });
  Future<void> updateDisplayName({
    required String groupId,
    required String displayName,
  });
  Future<void> leaveGroup(String groupId);
  Future<void> removeMember({required String groupId, required String userId});
  Future<String> rotateInviteCode(String groupId);
  Future<void> deleteMyCloudData();
}

/// Safe fallback when a build has no Supabase credentials configured.
class UnconfiguredCrewService implements CrewService {
  const UnconfiguredCrewService();

  @override
  bool get isConfigured => false;

  @override
  String? get currentUserId => null;

  @override
  Future<String> ensureSignedIn() =>
      Future.error(const CrewNotConfiguredException());

  @override
  Future<CrewGroup> createGroup({
    required String name,
    required String displayName,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<CrewGroup> joinGroup({
    required String inviteCode,
    required String displayName,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<List<CrewGroup>> listMyGroups() async => const [];

  @override
  Future<List<CrewMember>> fetchMembers(String groupId) async => const [];

  @override
  Future<List<CrewActivity>> fetchFeed(String groupId, {int limit = 40}) async =>
      const [];

  @override
  Future<void> publishActivity({
    required String groupId,
    required String displayName,
    required WorkoutActivityPayload payload,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<void> syncMemberMilestones({
    required String groupId,
    required int totalWorkouts,
    required List<int> earnedMilestones,
  }) async {}

  @override
  Future<void> setReaction({
    required String activityId,
    required String emoji,
    required bool present,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<void> toggleReaction({
    required String activityId,
    required String emoji,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<void> updateDisplayName({
    required String groupId,
    required String displayName,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<void> leaveGroup(String groupId) =>
      Future.error(const CrewNotConfiguredException());

  @override
  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) => Future.error(const CrewNotConfiguredException());

  @override
  Future<String> rotateInviteCode(String groupId) =>
      Future.error(const CrewNotConfiguredException());

  @override
  Future<void> deleteMyCloudData() async {}
}

/// Production [CrewService] backed by Supabase Postgres, RLS, and Anonymous Auth.
class SupabaseCrewService implements CrewService {
  final Future<SupabaseClient> Function() _ensureInitialized;
  final SupabaseClient? Function()? clientGetter;
  SupabaseClient? _client;

  SupabaseCrewService({
    Future<SupabaseClient> Function()? ensureInitialized,
    this.clientGetter,
    SupabaseClient? client,
  }) : assert(ensureInitialized != null || client != null),
       _client = client,
       _ensureInitialized = ensureInitialized ?? (() async => client!);

  Future<SupabaseClient> _getClient() async {
    final existing = _client ?? clientGetter?.call();
    if (existing != null) {
      _client = existing;
      return existing;
    }
    final initialized = await _ensureInitialized();
    _client = initialized;
    return initialized;
  }

  @override
  bool get isConfigured => true;

  @override
  String? get currentUserId =>
      (_client ?? clientGetter?.call())?.auth.currentUser?.id;

  @override
  Future<String> ensureSignedIn() async {
    final client = await _getClient();
    final session = client.auth.currentSession;
    final user = client.auth.currentUser;
    if (session != null) {
      if (session.isExpired) {
        final refreshed = await client.auth.refreshSession();
        final refreshedUser = refreshed.user ?? client.auth.currentUser;
        if (refreshedUser != null) return refreshedUser.id;
        throw const CrewException('Could not refresh your session.');
      }
      if (user != null) return user.id;
    }
    if (user != null) return user.id;

    final response = await client.auth.signInAnonymously();
    final anonUser = response.user;
    if (anonUser == null) {
      throw const CrewException('Could not start an anonymous session.');
    }
    return anonUser.id;
  }

  @override
  Future<CrewGroup> createGroup({
    required String name,
    required String displayName,
  }) async {
    final client = await _getClient();
    await ensureSignedIn();
    final data = await client.rpc(
      'create_group',
      params: {'p_name': name.trim(), 'p_display_name': displayName.trim()},
    );
    return CrewGroup.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<CrewGroup> joinGroup({
    required String inviteCode,
    required String displayName,
  }) async {
    final client = await _getClient();
    await ensureSignedIn();
    final data = await client.rpc(
      'join_group_by_code',
      params: {
        'p_code': normalizeInviteCode(inviteCode),
        'p_display_name': displayName.trim(),
      },
    );
    return CrewGroup.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> _refreshSessionIfExpired(SupabaseClient client) async {
    final session = client.auth.currentSession;
    if (session != null && session.isExpired) {
      await client.auth.refreshSession();
    }
  }

  @override
  Future<List<CrewGroup>> listMyGroups() async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await client
        .from('groups')
        .select()
        .order('created_at', ascending: true);
    return [
      for (final row in rows as List<dynamic>)
        CrewGroup.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  @override
  Future<List<CrewMember>> fetchMembers(String groupId) async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);
    final rows = await client
        .from('group_members')
        .select()
        .eq('group_id', groupId)
        .order('joined_at', ascending: true);
    return [
      for (final row in rows as List<dynamic>)
        CrewMember.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  @override
  Future<List<CrewActivity>> fetchFeed(String groupId, {int limit = 40}) async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);
    final rows = await client
        .from('workout_activities')
        .select('*, activity_reactions(activity_id, user_id, emoji)')
        .eq('group_id', groupId)
        .order('finished_at', ascending: false)
        .limit(limit);

    return [
      for (final raw in rows as List<dynamic>)
        _parseActivityWithReactions(Map<String, dynamic>.from(raw as Map)),
    ];
  }

  CrewActivity _parseActivityWithReactions(Map<String, dynamic> map) {
    final rawReactions =
        map['activity_reactions'] as List<dynamic>? ?? const [];
    final reactions = [
      for (final r in rawReactions)
        CrewReaction.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
    return CrewActivity.fromJson(map, reactions: reactions);
  }

  @override
  Future<void> publishActivity({
    required String groupId,
    required String displayName,
    required WorkoutActivityPayload payload,
  }) async {
    final client = await _getClient();
    final uid = await ensureSignedIn();
    final sanitizedMilestones =
        payload.earnedMilestones.where(isWorkoutMilestone).toSet().toList()
          ..sort();
    final validUnlocked =
        payload.unlockedMilestone != null &&
            isWorkoutMilestone(payload.unlockedMilestone!)
        ? payload.unlockedMilestone
        : null;

    final baseRow = <String, dynamic>{
      'group_id': groupId,
      'user_id': uid,
      'local_session_id': payload.localSessionId,
      'display_name': displayName.trim(),
      'program_name': payload.programName,
      'day_name': payload.dayName,
      'workout_kind': payload.workoutKind.wireValue,
      'duration_minutes': payload.durationMinutes,
      'total_sets': payload.totalSets,
      'total_volume_kg': payload.totalVolumeKg,
      'distance_meters': payload.distanceMeters,
      'top_lift_summary': payload.topLiftSummary,
      'streak_days': payload.streakDays,
      'finished_at': payload.finishedAt.toUtc().toIso8601String(),
    };
    final fullRow = <String, dynamic>{
      ...baseRow,
      'total_workouts': payload.totalWorkouts,
      'earned_milestones': sanitizedMilestones,
      'unlocked_milestone': validUnlocked,
    };

    try {
      await client
          .from('workout_activities')
          .upsert(fullRow, onConflict: 'group_id,user_id,local_session_id');
    } on PostgrestException catch (error) {
      final code = (error.code ?? '').trim().toUpperCase();
      if (code == '42703' || code == 'PGRST204') {
        await client
            .from('workout_activities')
            .upsert(baseRow, onConflict: 'group_id,user_id,local_session_id');
      } else {
        rethrow;
      }
    }
  }

  @override
  Future<void> syncMemberMilestones({
    required String groupId,
    required int totalWorkouts,
    required List<int> earnedMilestones,
  }) async {
    final client = await _getClient();
    await ensureSignedIn();
    final sanitized =
        earnedMilestones.where(isWorkoutMilestone).toSet().toList()..sort();
    try {
      await client.rpc(
        'sync_member_milestones',
        params: {
          'p_group_id': groupId,
          'p_total_workouts': totalWorkouts,
          'p_earned_milestones': sanitized,
        },
      );
    } on PostgrestException catch (error) {
      final code = (error.code ?? '').trim().toUpperCase();
      if (code == '42883' ||
          code == 'PGRST202' ||
          code == '42703' ||
          code == 'PGRST204') {
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> setReaction({
    required String activityId,
    required String emoji,
    required bool present,
  }) async {
    final client = await _getClient();
    final uid = await ensureSignedIn();
    if (present) {
      await client.from('activity_reactions').upsert(
        {'activity_id': activityId, 'user_id': uid, 'emoji': emoji},
        onConflict: 'activity_id,user_id,emoji',
        ignoreDuplicates: true,
      );
    } else {
      await client
          .from('activity_reactions')
          .delete()
          .eq('activity_id', activityId)
          .eq('user_id', uid)
          .eq('emoji', emoji);
    }
  }

  @override
  Future<void> toggleReaction({
    required String activityId,
    required String emoji,
  }) async {
    final client = await _getClient();
    final uid = await ensureSignedIn();
    final existing = await client
        .from('activity_reactions')
        .select('activity_id')
        .eq('activity_id', activityId)
        .eq('user_id', uid)
        .eq('emoji', emoji);
    final isPresent = (existing as List).isNotEmpty;
    await setReaction(
      activityId: activityId,
      emoji: emoji,
      present: !isPresent,
    );
  }

  @override
  Future<void> updateDisplayName({
    required String groupId,
    required String displayName,
  }) async {
    final client = await _getClient();
    final uid = await ensureSignedIn();
    await client
        .from('group_members')
        .update({'display_name': displayName.trim()})
        .eq('group_id', groupId)
        .eq('user_id', uid);
  }

  @override
  Future<void> leaveGroup(String groupId) async {
    final client = await _getClient();
    final uid = await ensureSignedIn();
    await client
        .from('group_members')
        .delete()
        .eq('group_id', groupId)
        .eq('user_id', uid);
  }

  @override
  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);
    await client
        .from('group_members')
        .delete()
        .eq('group_id', groupId)
        .eq('user_id', userId);
  }

  @override
  Future<String> rotateInviteCode(String groupId) async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);
    final code = await client.rpc(
      'rotate_invite_code',
      params: {'p_group_id': groupId},
    );
    return code as String;
  }

  @override
  Future<void> deleteMyCloudData() async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);
    if (client.auth.currentUser == null) return;
    await client.rpc('delete_my_cloud_data');
  }
}

/// Deterministic in-memory [CrewService] for unit and widget tests.
class InMemoryCrewService implements CrewService {
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  final Random _random = Random(42);
  String _userId;
  bool failNextNetworkCall = false;
  bool isOffline = false;

  final Map<String, CrewGroup> _groups = {};
  final Map<String, List<CrewMember>> _members = {};
  final Map<String, List<CrewActivity>> _activities = {};
  int _idCounter = 1;

  InMemoryCrewService({String initialUserId = 'user-me'})
    : _userId = initialUserId;

  void switchActiveUser(String userId) {
    _userId = userId;
  }

  /// Test helper to seed a member's total workouts and milestone tokens.
  void seedMemberMilestones({
    required String groupId,
    required String userId,
    required int totalWorkouts,
    List<int>? earnedMilestones,
  }) {
    final list = _members[groupId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.userId == userId);
    if (idx == -1) return;
    final resolved =
        (earnedMilestones ?? milestonesReachedForCount(totalWorkouts))
            .where(isWorkoutMilestone)
            .toSet()
            .toList()
          ..sort();
    list[idx] = list[idx].copyWith(
      totalWorkouts: totalWorkouts,
      earnedMilestones: resolved,
    );
  }

  void _checkOnline() {
    if (isOffline || failNextNetworkCall) {
      failNextNetworkCall = false;
      throw const CrewOfflineException('Device is offline');
    }
  }

  String _nextCode() {
    while (true) {
      final code = List.generate(
        6,
        (_) => _alphabet[_random.nextInt(_alphabet.length)],
      ).join();
      if (!_groups.values.any((g) => g.inviteCode == code)) return code;
    }
  }

  @override
  bool get isConfigured => true;

  @override
  String? get currentUserId => _userId;

  @override
  Future<String> ensureSignedIn() async {
    _checkOnline();
    return _userId;
  }

  @override
  Future<CrewGroup> createGroup({
    required String name,
    required String displayName,
  }) async {
    _checkOnline();
    final id = 'group-${_idCounter++}';
    final now = DateTime.now();
    final group = CrewGroup(
      id: id,
      name: name.trim(),
      inviteCode: _nextCode(),
      ownerId: _userId,
      createdAt: now,
    );
    _groups[id] = group;
    _members[id] = [
      CrewMember(
        groupId: id,
        userId: _userId,
        displayName: displayName.trim(),
        role: 'owner',
        joinedAt: now,
      ),
    ];
    _activities[id] = [];
    return group;
  }

  @override
  Future<CrewGroup> joinGroup({
    required String inviteCode,
    required String displayName,
  }) async {
    _checkOnline();
    final normalized = normalizeInviteCode(inviteCode);
    CrewGroup? match;
    for (final g in _groups.values) {
      if (g.inviteCode == normalized) {
        match = g;
        break;
      }
    }
    if (match == null) {
      throw const CrewException('Group not found for invite code');
    }
    final list = _members[match.id]!;
    final existingIdx = list.indexWhere((m) => m.userId == _userId);
    if (existingIdx >= 0) {
      final existing = list[existingIdx];
      list[existingIdx] = existing.copyWith(displayName: displayName.trim());
      return match;
    }
    if (list.length >= match.maxMembers) {
      throw const CrewException('This group is full');
    }
    list.add(
      CrewMember(
        groupId: match.id,
        userId: _userId,
        displayName: displayName.trim(),
        role: 'member',
        joinedAt: DateTime.now(),
      ),
    );
    return match;
  }

  @override
  Future<List<CrewGroup>> listMyGroups() async {
    _checkOnline();
    return [
      for (final group in _groups.values)
        if ((_members[group.id] ?? const []).any((m) => m.userId == _userId))
          group,
    ];
  }

  @override
  Future<List<CrewMember>> fetchMembers(String groupId) async {
    _checkOnline();
    return List.unmodifiable(_members[groupId] ?? const []);
  }

  @override
  Future<List<CrewActivity>> fetchFeed(String groupId, {int limit = 40}) async {
    _checkOnline();
    final list = [...(_activities[groupId] ?? const <CrewActivity>[])]
      ..sort((a, b) => b.finishedAt.compareTo(a.finishedAt));
    return list.take(limit).toList();
  }

  @override
  Future<void> publishActivity({
    required String groupId,
    required String displayName,
    required WorkoutActivityPayload payload,
  }) async {
    _checkOnline();
    final list = _activities[groupId];
    if (list == null) return;
    final sanitizedMilestones =
        payload.earnedMilestones.where(isWorkoutMilestone).toSet().toList()
          ..sort();
    final validUnlocked =
        payload.unlockedMilestone != null &&
            isWorkoutMilestone(payload.unlockedMilestone!)
        ? payload.unlockedMilestone
        : null;

    final membersList = _members[groupId];
    if (membersList != null) {
      final mIdx = membersList.indexWhere((m) => m.userId == _userId);
      if (mIdx >= 0) {
        final existing = membersList[mIdx];
        final nextTotal = max(existing.totalWorkouts, payload.totalWorkouts);
        final merged = <int>{
          ...existing.effectiveMilestones,
          ...sanitizedMilestones,
          ...milestonesReachedForCount(nextTotal),
          if (validUnlocked != null) validUnlocked,
        }.toList()
          ..sort();
        membersList[mIdx] = existing.copyWith(
          totalWorkouts: nextTotal,
          earnedMilestones: merged,
        );
      }
    }

    final idx = list.indexWhere(
      (a) =>
          a.userId == _userId && a.localSessionId == payload.localSessionId,
    );
    final activity = CrewActivity(
      id: idx >= 0 ? list[idx].id : 'act-${_idCounter++}',
      groupId: groupId,
      userId: _userId,
      localSessionId: payload.localSessionId,
      displayName: displayName.trim(),
      programName: payload.programName,
      dayName: payload.dayName,
      workoutKind: payload.workoutKind,
      durationMinutes: payload.durationMinutes,
      totalSets: payload.totalSets,
      totalVolumeKg: payload.totalVolumeKg,
      distanceMeters: payload.distanceMeters,
      topLiftSummary: payload.topLiftSummary,
      streakDays: payload.streakDays,
      finishedAt: payload.finishedAt,
      reactions: idx >= 0 ? list[idx].reactions : const [],
      totalWorkouts: payload.totalWorkouts,
      earnedMilestones: sanitizedMilestones,
      unlockedMilestone: validUnlocked,
    );
    if (idx >= 0) {
      list[idx] = activity;
    } else {
      list.add(activity);
    }
  }

  @override
  Future<void> syncMemberMilestones({
    required String groupId,
    required int totalWorkouts,
    required List<int> earnedMilestones,
  }) async {
    _checkOnline();
    final list = _members[groupId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.userId == _userId);
    if (idx == -1) return;
    final current = list[idx];
    final nextTotal = max(current.totalWorkouts, totalWorkouts);
    final merged = <int>{
      ...current.effectiveMilestones,
      ...earnedMilestones.where(isWorkoutMilestone),
      ...milestonesReachedForCount(nextTotal),
    }.toList()
      ..sort();
    list[idx] = current.copyWith(
      totalWorkouts: nextTotal,
      earnedMilestones: merged,
    );
  }

  @override
  Future<void> setReaction({
    required String activityId,
    required String emoji,
    required bool present,
  }) async {
    _checkOnline();
    for (final list in _activities.values) {
      final idx = list.indexWhere((a) => a.id == activityId);
      if (idx == -1) continue;
      final activity = list[idx];
      final updated = [...activity.reactions];
      final rIdx = updated.indexWhere(
        (r) => r.userId == _userId && r.emoji == emoji,
      );
      if (present) {
        if (rIdx == -1) {
          updated.add(
            CrewReaction(
              activityId: activityId,
              userId: _userId,
              emoji: emoji,
            ),
          );
        }
      } else if (rIdx >= 0) {
        updated.removeAt(rIdx);
      }
      list[idx] = activity.copyWith(reactions: updated);
      return;
    }
  }

  @override
  Future<void> toggleReaction({
    required String activityId,
    required String emoji,
  }) async {
    _checkOnline();
    for (final list in _activities.values) {
      final idx = list.indexWhere((a) => a.id == activityId);
      if (idx == -1) continue;
      final activity = list[idx];
      final isPresent = activity.hasReacted(emoji, _userId);
      await setReaction(
        activityId: activityId,
        emoji: emoji,
        present: !isPresent,
      );
      return;
    }
  }

  @override
  Future<void> updateDisplayName({
    required String groupId,
    required String displayName,
  }) async {
    _checkOnline();
    final list = _members[groupId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.userId == _userId);
    if (idx >= 0) {
      final m = list[idx];
      list[idx] = m.copyWith(displayName: displayName.trim());
    }
  }

  @override
  Future<void> leaveGroup(String groupId) async {
    _checkOnline();
    _members[groupId]?.removeWhere((m) => m.userId == _userId);
  }

  @override
  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) async {
    _checkOnline();
    _members[groupId]?.removeWhere((m) => m.userId == userId);
  }

  @override
  Future<String> rotateInviteCode(String groupId) async {
    _checkOnline();
    final group = _groups[groupId]!;
    final newCode = _nextCode();
    _groups[groupId] = group.copyWith(inviteCode: newCode);
    return newCode;
  }

  @override
  Future<void> deleteMyCloudData() async {
    _checkOnline();
    for (final list in _activities.values) {
      list.removeWhere((a) => a.userId == _userId);
    }
    for (final list in _members.values) {
      list.removeWhere((m) => m.userId == _userId);
    }
    _groups.removeWhere((_, g) => g.ownerId == _userId);
  }
}
