import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/repositories/crew_cache_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late DateTime currentNow;
  late CrewCacheRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    currentNow = DateTime(2026, 11, 1, 10, 0);
    repo = CrewCacheRepository(db, now: () => currentNow);
  });

  tearDown(() => db.close());

  CrewGroup sampleGroup(String id, String name) => CrewGroup(
    id: id,
    name: name,
    inviteCode: 'K7M4QP',
    ownerId: 'u-1',
    createdAt: DateTime.utc(2026, 10, 1),
  );

  CrewMember sampleMember(String groupId, String userId, String name) =>
      CrewMember(
        groupId: groupId,
        userId: userId,
        displayName: name,
        role: userId == 'u-1' ? 'owner' : 'member',
        joinedAt: DateTime.utc(2026, 10, 2),
      );

  CrewActivity sampleActivity(
    String id,
    String groupId, {
    List<CrewReaction> reactions = const [],
  }) => CrewActivity(
    id: id,
    groupId: groupId,
    userId: 'u-2',
    localSessionId: 7,
    displayName: 'Sam',
    programName: 'Endurance Running',
    dayName: 'Tempo 5K',
    workoutKind: CrewWorkoutKind.endurance,
    durationMinutes: 28,
    totalSets: 1,
    totalVolumeKg: 0,
    distanceMeters: 5000,
    streakDays: 3,
    finishedAt: DateTime.utc(2026, 10, 20, 7, 30),
    reactions: reactions,
  );

  test('caches and retrieves groups, members, and feed with timestamps', () async {
    expect(await repo.getGroups(), isEmpty);
    expect((await repo.getMembers('g1')).members, isEmpty);
    expect((await repo.getFeed('g1')).activities, isEmpty);
    expect(await repo.getGroupUpdatedAt('g1'), isNull);

    final g1 = sampleGroup('g1', 'Morning Crew');
    final g2 = sampleGroup('g2', 'Run Club');
    await repo.saveGroups([g1, g2]);

    currentNow = DateTime(2026, 11, 1, 10, 5);
    await repo.saveMembers('g1', [
      sampleMember('g1', 'u-1', 'Alex'),
      sampleMember('g1', 'u-2', 'Sam'),
    ]);

    currentNow = DateTime(2026, 11, 1, 10, 12);
    await repo.saveFeed('g1', [
      sampleActivity(
        'a1',
        'g1',
        reactions: const [
          CrewReaction(activityId: 'a1', userId: 'u-1', emoji: '🔥'),
        ],
      ),
    ]);

    final groups = await repo.getGroups();
    expect(groups.map((g) => g.id).toList(), ['g1', 'g2']);

    final membersResult = await repo.getMembers('g1');
    expect(membersResult.members, hasLength(2));
    expect(membersResult.members.last.displayName, 'Sam');
    expect(membersResult.updatedAt, DateTime(2026, 11, 1, 10, 5));

    final feedResult = await repo.getFeed('g1');
    expect(feedResult.activities, hasLength(1));
    expect(feedResult.activities.first.reactions, hasLength(1));
    expect(feedResult.updatedAt, DateTime(2026, 11, 1, 10, 12));

    expect(
      await repo.getGroupUpdatedAt('g1'),
      DateTime(2026, 11, 1, 10, 12),
    );
  });

  test('removeGroupData removes target group data without affecting siblings', () async {
    await repo.saveGroups([
      sampleGroup('g1', 'Crew 1'),
      sampleGroup('g2', 'Crew 2'),
    ]);
    await repo.saveMembers('g1', [sampleMember('g1', 'u-1', 'Alex')]);
    await repo.saveFeed('g1', [sampleActivity('a1', 'g1')]);
    await repo.saveMembers('g2', [sampleMember('g2', 'u-1', 'Alex')]);
    await repo.saveFeed('g2', [sampleActivity('a2', 'g2')]);

    await repo.removeGroupData('g1');

    final groups = await repo.getGroups();
    expect(groups.map((g) => g.id).toList(), ['g2']);
    expect((await repo.getMembers('g1')).members, isEmpty);
    expect((await repo.getFeed('g1')).activities, isEmpty);
    expect((await repo.getMembers('g2')).members, hasLength(1));
    expect((await repo.getFeed('g2')).activities, hasLength(1));
  });

  test('clearAll removes all cached SQLite rows and cached user ID', () async {
    await repo.saveCachedUserId('user-123');
    await repo.saveGroups([sampleGroup('g1', 'Crew 1')]);
    await repo.saveFeed('g1', [sampleActivity('a1', 'g1')]);

    await repo.clearAll();

    expect(await repo.getCachedUserId(), isNull);
    expect(await repo.getGroups(), isEmpty);
    expect((await repo.getFeed('g1')).activities, isEmpty);
  });

  test('getCachedUserId/saveCachedUserId trims and clears safely', () async {
    expect(await repo.getCachedUserId(), isNull);
    await repo.saveCachedUserId('  user-abc  ');
    expect(await repo.getCachedUserId(), 'user-abc');

    await repo.saveCachedUserId('   ');
    expect(await repo.getCachedUserId(), isNull);
  });

  test('applyPendingReactions adds and removes reactions deterministically', () {
    final base = [
      sampleActivity(
        'a1',
        'g1',
        reactions: const [
          CrewReaction(activityId: 'a1', userId: 'u-other', emoji: '🔥'),
          CrewReaction(activityId: 'a1', userId: 'u-me', emoji: '💪'),
        ],
      ),
    ];

    final pending = [
      CrewReactionOutboxData(
        id: 1,
        groupId: 'g1',
        activityId: 'a1',
        emoji: '🔥',
        desiredPresent: true,
        createdAt: currentNow,
        attempts: 0,
      ),
      CrewReactionOutboxData(
        id: 2,
        groupId: 'g1',
        activityId: 'a1',
        emoji: '💪',
        desiredPresent: false,
        createdAt: currentNow,
        attempts: 0,
      ),
    ];

    // No-op when user ID is null or empty.
    expect(repo.applyPendingReactions(base, pending, null), same(base));
    expect(repo.applyPendingReactions(base, pending, ''), same(base));

    final overlaid = repo.applyPendingReactions(base, pending, 'u-me');
    expect(overlaid.first.reactionCount('🔥'), 2);
    expect(overlaid.first.hasReacted('🔥', 'u-me'), isTrue);
    expect(overlaid.first.reactionCount('💪'), 0);
    expect(overlaid.first.hasReacted('💪', 'u-me'), isFalse);

    // Re-applying desiredPresent=true does not duplicate existing reaction.
    final reapplied = repo.applyPendingReactions(overlaid, pending, 'u-me');
    expect(reapplied.first.reactionCount('🔥'), 2);
  });

  test('SharedPreferences helpers handle MissingPluginException safely', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw MissingPluginException('missing in test');
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    // Reset SharedPreferences cached instance via fallback helper check:
    // Even if channel throws MissingPluginException, repo methods must not throw.
    await expectLater(repo.saveCachedUserId('u-1'), completes);
    await expectLater(repo.getCachedUserId(), completion(anything));
  });

  test('database upgrades from v4 and v5 to v6 cleanly', () async {
    final prevWarn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = prevWarn);

    final dir = await Directory.systemTemp.createTemp('crew_db_upgrade_');
    addTearDown(() => dir.delete(recursive: true));

    // Simulate a v4 database file on disk.
    final v4File = File('${dir.path}/v4.sqlite');
    final seedV4 = AppDatabase(NativeDatabase(v4File));
    await seedV4.into(seedV4.workoutSessions).insert(
      WorkoutSessionsCompanion.insert(
        programId: 'p1',
        weekId: 'w1',
        dayId: 'd1',
        dayName: 'Upper A',
      ),
    );
    await seedV4.close();

    var rolledBackV4 = false;
    final upgradedFromV4 = AppDatabase(
      NativeDatabase(
        v4File,
        setup: (raw) {
          if (rolledBackV4) return;
          rolledBackV4 = true;
          raw.execute('DROP TABLE IF EXISTS group_sync_outbox');
          raw.execute('DROP TABLE IF EXISTS crew_reaction_outbox');
          raw.execute('DROP TABLE IF EXISTS crew_cache');
          raw.execute('PRAGMA user_version = 4');
        },
      ),
    );
    addTearDown(upgradedFromV4.close);

    final v4Version = await upgradedFromV4
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(v4Version.data.values.single, upgradedFromV4.schemaVersion);
    expect(await upgradedFromV4.select(upgradedFromV4.workoutSessions).get(), hasLength(1));

    // Simulate a v5 database file on disk (group_sync_outbox without next_retry_at).
    final v5File = File('${dir.path}/v5.sqlite');
    final seedV5 = AppDatabase(NativeDatabase(v5File));
    await seedV5.select(seedV5.groupSyncOutbox).get();
    await seedV5.close();

    var rolledBackV5 = false;
    final upgradedFromV5 = AppDatabase(
      NativeDatabase(
        v5File,
        setup: (raw) {
          if (rolledBackV5) return;
          rolledBackV5 = true;
          raw.execute('DROP TABLE IF EXISTS crew_reaction_outbox');
          raw.execute('DROP TABLE IF EXISTS crew_cache');
          raw.execute('DROP TABLE IF EXISTS group_sync_outbox');
          raw.execute('''
            CREATE TABLE group_sync_outbox (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              local_session_id INTEGER NOT NULL,
              payload_json TEXT NOT NULL,
              created_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
              attempts INTEGER NOT NULL DEFAULT 0,
              last_error TEXT NULL
            )
          ''');
          raw.execute('''
            INSERT INTO group_sync_outbox (local_session_id, payload_json)
            VALUES (99, '{"dayName":"Push"}')
          ''');
          raw.execute('PRAGMA user_version = 5');
        },
      ),
    );
    addTearDown(upgradedFromV5.close);

    final outboxRows = await upgradedFromV5.select(upgradedFromV5.groupSyncOutbox).get();
    expect(outboxRows, hasLength(1));
    expect(outboxRows.first.localSessionId, 99);
    expect(outboxRows.first.nextRetryAt, isNull);
    final v5Version = await upgradedFromV5
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(v5Version.data.values.single, upgradedFromV5.schemaVersion);
  });
}
