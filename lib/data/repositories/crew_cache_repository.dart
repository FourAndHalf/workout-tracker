import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/crew_model.dart';

/// Safely obtains [SharedPreferences] without throwing in unit/widget tests
/// that do not register platform channels or initialize a binding.
Future<SharedPreferences?> safeSharedPreferences() async {
  try {
    return await SharedPreferences.getInstance();
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  } on FlutterError {
    return null;
  }
}

/// Persistent SQLite + SharedPreferences cache for Training Crew groups,
/// member rosters, activity feeds, and cached anonymous identity.
class CrewCacheRepository {
  static const cachedUserIdPrefKey = 'crew_cached_user_id';
  static const _groupsKey = 'groups';

  static String _membersKey(String groupId) => 'members:$groupId';
  static String _feedKey(String groupId) => 'feed:$groupId';

  final AppDatabase db;
  final DateTime Function() _now;

  CrewCacheRepository(this.db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  Future<String?> getCachedUserId() async {
    final prefs = await safeSharedPreferences();
    final value = prefs?.getString(cachedUserIdPrefKey)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  Future<void> saveCachedUserId(String? userId) async {
    final prefs = await safeSharedPreferences();
    if (prefs == null) return;
    final trimmed = userId?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await prefs.remove(cachedUserIdPrefKey);
    } else {
      await prefs.setString(cachedUserIdPrefKey, trimmed);
    }
  }

  Future<List<CrewGroup>> getGroups() async {
    final row = await _getRow(_groupsKey);
    if (row == null) return const [];
    try {
      final decoded = jsonDecode(row.jsonData) as List<dynamic>;
      return [
        for (final item in decoded)
          CrewGroup.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveGroups(List<CrewGroup> groups) async {
    await _putJson(_groupsKey, [for (final g in groups) g.toJson()]);
  }

  Future<({List<CrewMember> members, DateTime? updatedAt})> getMembers(
    String groupId,
  ) async {
    final row = await _getRow(_membersKey(groupId));
    if (row == null) return (members: const <CrewMember>[], updatedAt: null);
    try {
      final decoded = jsonDecode(row.jsonData) as List<dynamic>;
      final members = [
        for (final item in decoded)
          CrewMember.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
      return (members: members, updatedAt: row.updatedAt);
    } catch (_) {
      return (members: const <CrewMember>[], updatedAt: null);
    }
  }

  Future<void> saveMembers(String groupId, List<CrewMember> members) async {
    await _putJson(_membersKey(groupId), [for (final m in members) m.toJson()]);
  }

  Future<({List<CrewActivity> activities, DateTime? updatedAt})> getFeed(
    String groupId,
  ) async {
    final row = await _getRow(_feedKey(groupId));
    if (row == null) {
      return (activities: const <CrewActivity>[], updatedAt: null);
    }
    try {
      final decoded = jsonDecode(row.jsonData) as List<dynamic>;
      final activities = [
        for (final item in decoded)
          CrewActivity.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
      return (activities: activities, updatedAt: row.updatedAt);
    } catch (_) {
      return (activities: const <CrewActivity>[], updatedAt: null);
    }
  }

  Future<void> saveFeed(String groupId, List<CrewActivity> activities) async {
    await _putJson(_feedKey(groupId), [for (final a in activities) a.toJson()]);
  }

  Future<DateTime?> getGroupUpdatedAt(String groupId) async {
    final keys = [_feedKey(groupId), _membersKey(groupId), _groupsKey];
    final rows = await (db.select(
      db.crewCache,
    )..where((t) => t.cacheKey.isIn(keys))).get();
    DateTime? latest;
    for (final row in rows) {
      if (latest == null || row.updatedAt.isAfter(latest)) {
        latest = row.updatedAt;
      }
    }
    return latest;
  }

  Future<void> removeGroupData(String groupId) async {
    await db.transaction(() async {
      await (db.delete(db.crewCache)..where(
            (t) => t.cacheKey.isIn([_membersKey(groupId), _feedKey(groupId)]),
          ))
          .go();
      final currentGroups = await getGroups();
      if (currentGroups.isNotEmpty) {
        final filtered = [
          for (final group in currentGroups)
            if (group.id != groupId) group,
        ];
        await saveGroups(filtered);
      }
    });
  }

  Future<void> clearAll() async {
    await db.delete(db.crewCache).go();
    await saveCachedUserId(null);
  }

  /// Deterministically overlays pending local reaction intents on top of
  /// cached or freshly fetched [activities] so offline reactions remain visible
  /// without flickering until upload completes.
  List<CrewActivity> applyPendingReactions(
    List<CrewActivity> activities,
    List<CrewReactionOutboxData> pending,
    String? currentUserId,
  ) {
    if (pending.isEmpty || currentUserId == null || currentUserId.isEmpty) {
      return activities;
    }

    final byActivity = <String, List<CrewReactionOutboxData>>{};
    for (final item in pending) {
      (byActivity[item.activityId] ??= []).add(item);
    }

    return [
      for (final activity in activities)
        _applyForActivity(activity, byActivity[activity.id], currentUserId),
    ];
  }

  CrewActivity _applyForActivity(
    CrewActivity activity,
    List<CrewReactionOutboxData>? pendingForActivity,
    String currentUserId,
  ) {
    if (pendingForActivity == null || pendingForActivity.isEmpty) {
      return activity;
    }

    final reactions = [...activity.reactions];
    for (final item in pendingForActivity) {
      if (item.desiredPresent) {
        final exists = reactions.any(
          (r) => r.emoji == item.emoji && r.userId == currentUserId,
        );
        if (!exists) {
          reactions.add(
            CrewReaction(
              activityId: activity.id,
              userId: currentUserId,
              emoji: item.emoji,
            ),
          );
        }
      } else {
        reactions.removeWhere(
          (r) => r.emoji == item.emoji && r.userId == currentUserId,
        );
      }
    }
    return activity.copyWith(reactions: reactions);
  }

  Future<CrewCacheData?> _getRow(String key) {
    return (db.select(
      db.crewCache,
    )..where((t) => t.cacheKey.equals(key))).getSingleOrNull();
  }

  Future<void> _putJson(String key, Object data) async {
    await db
        .into(db.crewCache)
        .insertOnConflictUpdate(
          CrewCacheCompanion(
            cacheKey: Value(key),
            jsonData: Value(jsonEncode(data)),
            updatedAt: Value(_now()),
          ),
        );
  }
}
