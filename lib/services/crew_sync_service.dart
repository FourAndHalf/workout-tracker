import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/database/app_database.dart';
import '../data/models/crew_model.dart';
import '../data/repositories/crew_cache_repository.dart';
import 'connectivity_monitor.dart';
import 'crew_service.dart';

const crewDisplayNamePrefKey = 'crew_display_name';
const crewSelectedGroupIdPrefKey = 'crew_selected_group_id';
const crewKnownGroupIdsPrefKey = 'crew_known_group_ids';

/// Exponential backoff schedule for transient outbox upload failures.
class RetryBackoffPolicy {
  final Duration initialDelay;
  final Duration maxDelay;
  final int maxTerminalAttempts;

  const RetryBackoffPolicy({
    this.initialDelay = const Duration(seconds: 5),
    this.maxDelay = const Duration(minutes: 5),
    this.maxTerminalAttempts = 10,
  });

  Duration delayForAttempt(int attempt) {
    if (attempt <= 1) return initialDelay;
    final shift = (attempt - 1).clamp(0, 20);
    final millis = initialDelay.inMilliseconds * (1 << shift);
    final capped = millis.clamp(
      initialDelay.inMilliseconds,
      maxDelay.inMilliseconds,
    );
    return Duration(milliseconds: capped);
  }
}

/// Snapshot emitted on [CrewSyncService.statusStream] whenever the outbox changes.
class CrewSyncStatus {
  final int pendingWorkouts;
  final int pendingReactions;
  final int uploadedWorkouts;
  final int uploadedReactions;
  final bool isFlushing;
  final Set<String> pendingReactionKeys;
  final String? lastError;

  const CrewSyncStatus({
    this.pendingWorkouts = 0,
    this.pendingReactions = 0,
    this.uploadedWorkouts = 0,
    this.uploadedReactions = 0,
    this.isFlushing = false,
    this.pendingReactionKeys = const {},
    this.lastError,
  });

  int get pendingTotal => pendingWorkouts + pendingReactions;
  int get uploadedTotal => uploadedWorkouts + uploadedReactions;
}

/// Result of attempting to flush the local outboxes.
class CrewSyncResult {
  final int uploadedCount;
  final int remainingCount;
  final int uploadedWorkouts;
  final int uploadedReactions;
  final int remainingWorkouts;
  final int remainingReactions;

  const CrewSyncResult({
    required this.uploadedCount,
    required this.remainingCount,
    this.uploadedWorkouts = 0,
    this.uploadedReactions = 0,
    this.remainingWorkouts = 0,
    this.remainingReactions = 0,
  });
}

/// Classifies whether a sync failure is transient (retryable with backoff)
/// or terminal (e.g. deleted activity FK `23503`, RLS `42501`, check `23514`).
bool isTransientSyncError(Object error) {
  if (isOfflineCrewError(error)) return true;
  if (error is TimeoutException || error is AuthRetryableFetchException) {
    return true;
  }
  if (error is AuthException) {
    final code = error.statusCode ?? '';
    return code == '408' || code == '429' || code.startsWith('5');
  }
  if (error is PostgrestException) {
    final code = (error.code ?? '').trim().toUpperCase();
    const terminalCodes = {
      '23503', // foreign_key_violation (e.g. activity deleted)
      '23505', // unique_violation
      '22P02', // invalid_text_representation
      '23514', // check_violation
      '42501', // insufficient_privilege / RLS
      '42P01', // undefined_table
      'PGRST116',
      'PGRST301',
      '400',
      '401',
      '403',
      '404',
      '409',
      '422',
    };
    if (terminalCodes.contains(code)) return false;
    if (code == '408' || code == '429' || code.startsWith('5')) return true;

    final msg = error.message.toLowerCase();
    if (msg.contains('408') ||
        msg.contains('429') ||
        msg.contains('500') ||
        msg.contains('502') ||
        msg.contains('503') ||
        msg.contains('504') ||
        msg.contains('timeout')) {
      return true;
    }
    return false;
  }
  if (error is CrewException) return false;
  return true;
}

/// Offline-first sync engine for Training Crew workout activities and reactions.
///
/// Local Drift logging always completes first; finished workouts and reactions
/// are persisted in SQLite outboxes and uploaded idempotently once online.
class CrewSyncService {
  final AppDatabase db;
  final CrewService crewService;
  final CrewCacheRepository cacheRepo;
  final ConnectivityMonitor? connectivityMonitor;
  final DateTime Function() _now;
  final RetryBackoffPolicy backoffPolicy;

  final StreamController<CrewSyncStatus> _statusController =
      StreamController<CrewSyncStatus>.broadcast();

  Future<CrewSyncResult>? _activeFlush;
  bool _rerunRequested = false;
  bool _rerunIgnoreBackoff = false;
  bool _rerunScheduleRetries = false;
  Timer? _retryTimer;
  bool _disposed = false;

  CrewSyncService({
    required this.db,
    required this.crewService,
    CrewCacheRepository? cacheRepo,
    this.connectivityMonitor,
    DateTime Function()? now,
    this.backoffPolicy = const RetryBackoffPolicy(),
  }) : cacheRepo = cacheRepo ?? CrewCacheRepository(db, now: now),
       _now = now ?? DateTime.now;

  Stream<CrewSyncStatus> get statusStream => _statusController.stream;

  Future<String> getSavedDisplayName() async {
    final prefs = await safeSharedPreferences();
    final saved = prefs?.getString(crewDisplayNamePrefKey)?.trim();
    return (saved == null || saved.isEmpty) ? 'Athlete' : saved;
  }

  Future<void> saveDisplayName(String name) async {
    final prefs = await safeSharedPreferences();
    if (prefs == null) return;
    await prefs.setString(crewDisplayNamePrefKey, name.trim());
  }

  Future<void> cacheJoinedGroupIds(List<String> groupIds) async {
    final prefs = await safeSharedPreferences();
    if (prefs == null) return;
    await prefs.setStringList(crewKnownGroupIdsPrefKey, groupIds);
  }

  Future<List<String>> getCachedJoinedGroupIds() async {
    final prefs = await safeSharedPreferences();
    return prefs?.getStringList(crewKnownGroupIdsPrefKey) ?? const [];
  }

  Future<int> pendingWorkoutCount() async {
    if (_disposed) return 0;
    final rows = await db.select(db.groupSyncOutbox).get();
    return rows.length;
  }

  Future<int> pendingReactionCount() async {
    if (_disposed) return 0;
    final rows = await db.select(db.crewReactionOutbox).get();
    return rows.length;
  }

  /// Total number of queued workouts + reactions waiting in the local outboxes.
  Future<int> pendingCount() async {
    if (_disposed) return 0;
    final workouts = await pendingWorkoutCount();
    final reactions = await pendingReactionCount();
    return workouts + reactions;
  }

  Future<List<CrewReactionOutboxData>> getPendingReactions() async {
    if (_disposed) return const [];
    return (db.select(
      db.crewReactionOutbox,
    )..orderBy([(row) => OrderingTerm.asc(row.createdAt)])).get();
  }

  Future<Set<String>> pendingReactionKeys() async {
    final rows = await getPendingReactions();
    return {for (final r in rows) crewReactionKey(r.activityId, r.emoji)};
  }

  /// Clears both outboxes, cancels any scheduled retry timer, and notifies
  /// listeners on [statusStream].
  Future<void> clearOutboxes() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_disposed) return;
    await db.transaction(() async {
      await db.delete(db.groupSyncOutbox).go();
      await db.delete(db.crewReactionOutbox).go();
    });
    await _emitStatus();
  }

  /// Persists a completed session summary into the local outbox so it is never
  /// lost when finishing a workout offline, then attempts a best-effort flush.
  Future<void> enqueueCompletedSession({
    required WorkoutSession session,
    required List<ExerciseLog> logs,
    required String programName,
    required int streakDays,
    int totalWorkouts = 0,
    List<int> earnedMilestones = const [],
    int? unlockedMilestone,
    bool flushImmediately = true,
  }) async {
    if (_disposed) return;

    // Only enqueue if the user has joined at least one group. Solo users keep
    // zero unnecessary outbox rows.
    final cachedGroupIds = await getCachedJoinedGroupIds();
    final cachedGroups = cachedGroupIds.isEmpty
        ? await cacheRepo.getGroups()
        : const <CrewGroup>[];
    if (cachedGroupIds.isEmpty && cachedGroups.isEmpty) return;

    final payload = WorkoutActivityPayload.fromSessionLogs(
      session: session,
      logs: logs,
      programName: programName,
      streakDays: streakDays,
      totalWorkouts: totalWorkouts,
      earnedMilestones: earnedMilestones,
      unlockedMilestone: unlockedMilestone,
    );

    await db
        .into(db.groupSyncOutbox)
        .insert(
          GroupSyncOutboxCompanion.insert(
            localSessionId: session.id,
            payloadJson: jsonEncode(payload.toJson()),
            createdAt: Value(_now()),
          ),
        );

    await _emitStatus();

    if (flushImmediately && !_disposed) {
      final online = connectivityMonitor == null
          ? true
          : await connectivityMonitor!.isOnline;
      if (online && !_disposed) {
        try {
          await flushPending(ignoreBackoff: true);
        } catch (_) {
          // Offline or transient error: item stays safely in the outbox.
        }
      }
    }
  }

  /// Coalesces a reaction toggle into `crew_reaction_outbox`, updates the local
  /// cached feed immediately, and flushes best-effort when online.
  Future<void> enqueueReaction({
    required String groupId,
    required String activityId,
    required String emoji,
    required bool desiredPresent,
    bool flushImmediately = true,
  }) async {
    if (_disposed) return;
    final nowTime = _now();

    await db
        .into(db.crewReactionOutbox)
        .insert(
          CrewReactionOutboxCompanion.insert(
            groupId: groupId,
            activityId: activityId,
            emoji: emoji,
            desiredPresent: desiredPresent,
            createdAt: Value(nowTime),
          ),
          onConflict: DoUpdate(
            (old) => CrewReactionOutboxCompanion(
              groupId: Value(groupId),
              desiredPresent: Value(desiredPresent),
              createdAt: Value(nowTime),
              attempts: const Value(0),
              lastError: const Value(null),
              nextRetryAt: const Value(null),
            ),
            target: [
              db.crewReactionOutbox.activityId,
              db.crewReactionOutbox.emoji,
            ],
          ),
        );

    final cached = await cacheRepo.getFeed(groupId);
    if (cached.activities.isNotEmpty) {
      final uid =
          crewService.currentUserId ?? await cacheRepo.getCachedUserId();
      final pending = await getPendingReactions();
      final updated = cacheRepo.applyPendingReactions(
        cached.activities,
        pending,
        uid,
      );
      await cacheRepo.saveFeed(groupId, updated);
    }

    await _emitStatus();

    if (flushImmediately && !_disposed) {
      final online = connectivityMonitor == null
          ? true
          : await connectivityMonitor!.isOnline;
      if (online && !_disposed) {
        try {
          await flushPending(ignoreBackoff: true);
        } catch (_) {
          // Offline or transient error: reaction stays queued in outbox.
        }
      }
    }
  }

  /// Uploads pending workout and reaction outbox items idempotently.
  ///
  /// Uses single-flight coalescing: concurrent calls await the active pass and
  /// schedule an immediate rerun so newly enqueued items are never dropped.
  Future<CrewSyncResult> flushPending({
    bool ignoreBackoff = false,
    bool scheduleRetries = true,
  }) async {
    if (_disposed) {
      return const CrewSyncResult(uploadedCount: 0, remainingCount: 0);
    }
    if (!crewService.isConfigured) {
      final workouts = await pendingWorkoutCount();
      final reactions = await pendingReactionCount();
      return CrewSyncResult(
        uploadedCount: 0,
        remainingCount: workouts + reactions,
        remainingWorkouts: workouts,
        remainingReactions: reactions,
      );
    }

    if (_activeFlush != null) {
      _rerunRequested = true;
      _rerunIgnoreBackoff = _rerunIgnoreBackoff || ignoreBackoff;
      _rerunScheduleRetries = _rerunScheduleRetries || scheduleRetries;
      return _activeFlush!;
    }

    final future = _executeFlushLoop(
      ignoreBackoff: ignoreBackoff,
      scheduleRetries: scheduleRetries,
    );
    _activeFlush = future;
    return future;
  }

  Future<CrewSyncResult> _executeFlushLoop({
    required bool ignoreBackoff,
    required bool scheduleRetries,
  }) async {
    var totalUploadedWorkouts = 0;
    var totalUploadedReactions = 0;
    var curIgnoreBackoff = ignoreBackoff;
    var curScheduleRetries = scheduleRetries;
    _rerunIgnoreBackoff = false;
    _rerunScheduleRetries = false;

    try {
      while (!_disposed) {
        _rerunRequested = false;
        final pass = await _flushOnce(
          ignoreBackoff: curIgnoreBackoff,
          scheduleRetries: curScheduleRetries,
        );
        totalUploadedWorkouts += pass.uploadedWorkouts;
        totalUploadedReactions += pass.uploadedReactions;

        if (!_rerunRequested || _disposed) break;
        curIgnoreBackoff = _rerunIgnoreBackoff;
        curScheduleRetries = _rerunScheduleRetries;
        _rerunIgnoreBackoff = false;
        _rerunScheduleRetries = false;
      }

      if (_disposed) {
        return CrewSyncResult(
          uploadedCount: totalUploadedWorkouts + totalUploadedReactions,
          remainingCount: 0,
          uploadedWorkouts: totalUploadedWorkouts,
          uploadedReactions: totalUploadedReactions,
        );
      }

      final remainingWorkouts = await pendingWorkoutCount();
      final remainingReactions = await pendingReactionCount();
      return CrewSyncResult(
        uploadedCount: totalUploadedWorkouts + totalUploadedReactions,
        remainingCount: remainingWorkouts + remainingReactions,
        uploadedWorkouts: totalUploadedWorkouts,
        uploadedReactions: totalUploadedReactions,
        remainingWorkouts: remainingWorkouts,
        remainingReactions: remainingReactions,
      );
    } finally {
      _activeFlush = null;
    }
  }

  Future<({int uploadedWorkouts, int uploadedReactions})> _flushOnce({
    required bool ignoreBackoff,
    required bool scheduleRetries,
  }) async {
    _retryTimer?.cancel();
    _retryTimer = null;

    if (_disposed) return (uploadedWorkouts: 0, uploadedReactions: 0);

    if (connectivityMonitor != null && !(await connectivityMonitor!.isOnline)) {
      await _emitStatus(isFlushing: false);
      return (uploadedWorkouts: 0, uploadedReactions: 0);
    }
    if (_disposed) return (uploadedWorkouts: 0, uploadedReactions: 0);

    final nowTime = _now();
    final allWorkouts = await (db.select(
      db.groupSyncOutbox,
    )..orderBy([(row) => OrderingTerm.asc(row.createdAt)])).get();
    final allReactions = await (db.select(
      db.crewReactionOutbox,
    )..orderBy([(row) => OrderingTerm.asc(row.createdAt)])).get();

    final dueWorkouts = ignoreBackoff
        ? allWorkouts
        : [
            for (final row in allWorkouts)
              if (row.nextRetryAt == null || !row.nextRetryAt!.isAfter(nowTime))
                row,
          ];
    final dueReactions = ignoreBackoff
        ? allReactions
        : [
            for (final row in allReactions)
              if (row.nextRetryAt == null || !row.nextRetryAt!.isAfter(nowTime))
                row,
          ];

    if (dueWorkouts.isEmpty && dueReactions.isEmpty) {
      if (scheduleRetries && !_disposed) {
        await _scheduleNextRetryIfNeeded();
      }
      return (uploadedWorkouts: 0, uploadedReactions: 0);
    }

    await _emitStatus(isFlushing: true);

    var uploadedWorkouts = 0;
    var uploadedReactions = 0;
    var abortedOnTransient = false;
    String? lastError;

    if (dueWorkouts.isNotEmpty && !_disposed) {
      try {
        final uid = await crewService.ensureSignedIn();
        await cacheRepo.saveCachedUserId(uid);
        final groups = await crewService.listMyGroups();
        await cacheJoinedGroupIds([for (final g in groups) g.id]);
        await cacheRepo.saveGroups(groups);

        if (groups.isEmpty) {
          // User left all groups — clear stale workout outbox entries.
          await db.delete(db.groupSyncOutbox).go();
        } else {
          final displayName = await getSavedDisplayName();
          WorkoutActivityPayload? latestPublishedPayload;
          for (final row in dueWorkouts) {
            if (_disposed) break;
            try {
              final payload = WorkoutActivityPayload.fromJson(
                jsonDecode(row.payloadJson) as Map<String, dynamic>,
              );
              for (final group in groups) {
                await crewService.publishActivity(
                  groupId: group.id,
                  displayName: displayName,
                  payload: payload,
                );
              }
              await (db.delete(
                db.groupSyncOutbox,
              )..where((t) => t.id.equals(row.id))).go();
              uploadedWorkouts++;
              latestPublishedPayload = payload;
            } catch (error) {
              lastError = error.toString();
              final nextAttempts = row.attempts + 1;
              if (_shouldRetry(error, nextAttempts)) {
                final retryAt = _now().add(
                  backoffPolicy.delayForAttempt(nextAttempts),
                );
                await (db.update(
                  db.groupSyncOutbox,
                )..where((t) => t.id.equals(row.id))).write(
                  GroupSyncOutboxCompanion(
                    attempts: Value(nextAttempts),
                    lastError: Value(lastError),
                    nextRetryAt: Value(retryAt),
                  ),
                );
                abortedOnTransient = true;
                break;
              } else {
                // Terminal error or exhausted permanent non-offline attempts:
                // discard dead row so subsequent items do not head-of-line block.
                await (db.delete(
                  db.groupSyncOutbox,
                )..where((t) => t.id.equals(row.id))).go();
              }
            }
          }
          if (latestPublishedPayload != null &&
              !_disposed &&
              (latestPublishedPayload.totalWorkouts > 0 ||
                  latestPublishedPayload.earnedMilestones.isNotEmpty)) {
            for (final group in groups) {
              if (_disposed) break;
              try {
                await crewService.syncMemberMilestones(
                  groupId: group.id,
                  totalWorkouts: latestPublishedPayload.totalWorkouts,
                  earnedMilestones: latestPublishedPayload.earnedMilestones,
                );
              } catch (_) {
                // Best-effort milestone sync; ignore schema-lag or transient errors.
              }
            }
          }
        }
      } catch (error) {
        lastError = error.toString();
        final head = dueWorkouts.first;
        final nextAttempts = head.attempts + 1;
        if (isOfflineCrewError(error)) {
          abortedOnTransient = true;
        } else if (_shouldRetry(error, nextAttempts)) {
          abortedOnTransient = true;
          final retryAt = _now().add(
            backoffPolicy.delayForAttempt(nextAttempts),
          );
          await (db.update(
            db.groupSyncOutbox,
          )..where((t) => t.id.equals(head.id))).write(
            GroupSyncOutboxCompanion(
              attempts: Value(nextAttempts),
              lastError: Value(lastError),
              nextRetryAt: Value(retryAt),
            ),
          );
        } else {
          // Terminal error or exhausted permanent non-offline attempts:
          // discard dead head row so subsequent items / reactions aren't blocked.
          await (db.delete(
            db.groupSyncOutbox,
          )..where((t) => t.id.equals(head.id))).go();
        }
      }
    }

    if (!abortedOnTransient && dueReactions.isNotEmpty && !_disposed) {
      try {
        final uid = await crewService.ensureSignedIn();
        await cacheRepo.saveCachedUserId(uid);

        for (final row in dueReactions) {
          if (_disposed) break;
          try {
            await crewService.setReaction(
              activityId: row.activityId,
              emoji: row.emoji,
              present: row.desiredPresent,
            );
            await (db.delete(db.crewReactionOutbox)..where(
                  (t) =>
                      t.id.equals(row.id) &
                      t.desiredPresent.equals(row.desiredPresent) &
                      t.createdAt.equals(row.createdAt),
                ))
                .go();
            uploadedReactions++;
          } catch (error) {
            lastError = error.toString();
            final nextAttempts = row.attempts + 1;
            if (_shouldRetry(error, nextAttempts)) {
              final retryAt = _now().add(
                backoffPolicy.delayForAttempt(nextAttempts),
              );
              await (db.update(db.crewReactionOutbox)..where(
                    (t) =>
                        t.id.equals(row.id) &
                        t.desiredPresent.equals(row.desiredPresent) &
                        t.createdAt.equals(row.createdAt),
                  ))
                  .write(
                    CrewReactionOutboxCompanion(
                      attempts: Value(nextAttempts),
                      lastError: Value(lastError),
                      nextRetryAt: Value(retryAt),
                    ),
                  );
              abortedOnTransient = true;
              break;
            } else {
              // Terminal error (e.g. deleted activity FK 23503 or removed
              // from group RLS 42501): drop dead reaction row and continue.
              await (db.delete(db.crewReactionOutbox)..where(
                    (t) =>
                        t.id.equals(row.id) &
                        t.desiredPresent.equals(row.desiredPresent) &
                        t.createdAt.equals(row.createdAt),
                  ))
                  .go();
            }
          }
        }
      } catch (error) {
        lastError = error.toString();
        final head = dueReactions.first;
        final nextAttempts = head.attempts + 1;
        if (isOfflineCrewError(error)) {
          abortedOnTransient = true;
        } else if (_shouldRetry(error, nextAttempts)) {
          abortedOnTransient = true;
          final retryAt = _now().add(
            backoffPolicy.delayForAttempt(nextAttempts),
          );
          await (db.update(db.crewReactionOutbox)..where(
                (t) =>
                    t.id.equals(head.id) &
                    t.desiredPresent.equals(head.desiredPresent) &
                    t.createdAt.equals(head.createdAt),
              ))
              .write(
                CrewReactionOutboxCompanion(
                  attempts: Value(nextAttempts),
                  lastError: Value(lastError),
                  nextRetryAt: Value(retryAt),
                ),
              );
        } else {
          await (db.delete(db.crewReactionOutbox)..where(
                (t) =>
                    t.id.equals(head.id) &
                    t.desiredPresent.equals(head.desiredPresent) &
                    t.createdAt.equals(head.createdAt),
              ))
              .go();
        }
      }
    }

    if (!_disposed && scheduleRetries) {
      await _scheduleNextRetryIfNeeded();
    }

    if (!_disposed) {
      await _emitStatus(
        uploadedWorkouts: uploadedWorkouts,
        uploadedReactions: uploadedReactions,
        isFlushing: false,
        lastError: lastError,
      );
    }

    return (
      uploadedWorkouts: uploadedWorkouts,
      uploadedReactions: uploadedReactions,
    );
  }

  bool _shouldRetry(Object error, int nextAttempts) {
    if (isOfflineCrewError(error)) return true;
    if (!isTransientSyncError(error)) return false;
    return nextAttempts < backoffPolicy.maxTerminalAttempts;
  }

  Future<void> _scheduleNextRetryIfNeeded() async {
    if (_disposed) return;
    if (connectivityMonitor != null && !(await connectivityMonitor!.isOnline)) {
      return;
    }
    if (_disposed) return;

    final workouts = await db.select(db.groupSyncOutbox).get();
    final reactions = await db.select(db.crewReactionOutbox).get();

    DateTime? earliest;
    for (final row in workouts) {
      final retryAt = row.nextRetryAt;
      if (retryAt != null && (earliest == null || retryAt.isBefore(earliest))) {
        earliest = retryAt;
      }
    }
    for (final row in reactions) {
      final retryAt = row.nextRetryAt;
      if (retryAt != null && (earliest == null || retryAt.isBefore(earliest))) {
        earliest = retryAt;
      }
    }

    if (earliest == null || _disposed) return;
    final rawDelay = earliest.difference(_now());
    final delay = rawDelay.isNegative ? Duration.zero : rawDelay;

    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (_disposed) return;
      unawaited(flushPending(ignoreBackoff: false));
    });
  }

  Future<void> _emitStatus({
    int uploadedWorkouts = 0,
    int uploadedReactions = 0,
    bool isFlushing = false,
    String? lastError,
  }) async {
    if (_disposed || _statusController.isClosed) return;
    final workouts = await pendingWorkoutCount();
    final reactionRows = await getPendingReactions();
    if (_disposed || _statusController.isClosed) return;

    _statusController.add(
      CrewSyncStatus(
        pendingWorkouts: workouts,
        pendingReactions: reactionRows.length,
        uploadedWorkouts: uploadedWorkouts,
        uploadedReactions: uploadedReactions,
        isFlushing: isFlushing,
        pendingReactionKeys: {
          for (final r in reactionRows) crewReactionKey(r.activityId, r.emoji),
        },
        lastError: lastError,
      ),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (!_statusController.isClosed) {
      unawaited(_statusController.close());
    }
  }
}
