import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/legal/third_party_licenses.dart';
import 'data/database/app_database.dart';
import 'data/repositories/backup_repository.dart';
import 'data/repositories/crew_cache_repository.dart';
import 'data/repositories/marketplace_repository.dart';
import 'data/repositories/nutrition_repository.dart';
import 'data/repositories/program_repository.dart';
import 'data/repositories/progress_repository.dart';
import 'data/repositories/supplement_repository.dart';
import 'data/repositories/workout_repository.dart';
import 'services/backup_archive_service.dart';
import 'services/connectivity_monitor.dart';
import 'services/crew_service.dart';
import 'services/crew_sync_service.dart';
import 'services/daily_workout_alarm_service.dart';
import 'services/google_drive_backup_service.dart';
import 'services/marketplace_service.dart';

/// Lazy, idempotent Supabase initializer so cold starts offline never lock out
/// Training Crew features for the remainder of the app session.
abstract final class SupabaseBootstrap {
  static Future<SupabaseClient>? _pendingInit;
  static bool _initialized = false;

  static SupabaseClient? _existingClientOrNull() {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static SupabaseClient? get clientOrNull =>
      _initialized ? Supabase.instance.client : _existingClientOrNull();

  static Future<SupabaseClient> ensureInitialized() {
    if (_initialized) {
      return Future.value(Supabase.instance.client);
    }
    final existing = _existingClientOrNull();
    if (existing != null) {
      _initialized = true;
      return Future.value(existing);
    }
    final pending = _pendingInit;
    if (pending != null) return pending;

    if (!CrewConfig.isConfigured) {
      return Future.error(const CrewNotConfiguredException());
    }

    final future = Supabase.initialize(
      url: CrewConfig.supabaseUrl,
      publishableKey: CrewConfig.supabaseAnonKey,
    ).then((instance) {
      _initialized = true;
      return instance.client;
    }).whenComplete(() {
      _pendingInit = null;
    });

    _pendingInit = future;
    return future;
  }
}

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

final programRepositoryProvider = Provider<ProgramRepository>((ref) {
  final db = ref.watch(databaseProvider);
  return ProgramRepository(db);
});

final workoutRepositoryProvider = Provider<WorkoutRepository>((ref) {
  final db = ref.watch(databaseProvider);
  return WorkoutRepository(db);
});

final nutritionRepositoryProvider = Provider<NutritionRepository>((ref) {
  final db = ref.watch(databaseProvider);
  return NutritionRepository(db);
});

final progressRepositoryProvider = FutureProvider<ProgressRepository>((
  ref,
) async {
  return ProgressRepository(await SharedPreferences.getInstance());
});

final supplementRepositoryProvider = FutureProvider<SupplementRepository>((
  ref,
) async {
  return SupplementRepository(await SharedPreferences.getInstance());
});

final dailyWorkoutAlarmServiceProvider = Provider<DailyWorkoutAlarmService>((
  ref,
) {
  return DailyWorkoutAlarmService();
});

final connectivityMonitorProvider = Provider<ConnectivityMonitor>((ref) {
  final monitor = PlatformConnectivityMonitor();
  ref.onDispose(monitor.dispose);
  return monitor;
});

final crewCacheRepositoryProvider = Provider<CrewCacheRepository>((ref) {
  return CrewCacheRepository(ref.watch(databaseProvider));
});

final crewServiceProvider = Provider<CrewService>((ref) {
  if (CrewConfig.isConfigured) {
    return SupabaseCrewService(
      ensureInitialized: SupabaseBootstrap.ensureInitialized,
      clientGetter: () => SupabaseBootstrap.clientOrNull,
    );
  }
  return const UnconfiguredCrewService();
});

final crewSyncServiceProvider = Provider<CrewSyncService>((ref) {
  final sync = CrewSyncService(
    db: ref.watch(databaseProvider),
    crewService: ref.watch(crewServiceProvider),
    cacheRepo: ref.watch(crewCacheRepositoryProvider),
    connectivityMonitor: ref.watch(connectivityMonitorProvider),
  );
  ref.onDispose(sync.dispose);
  return sync;
});

final marketplaceServiceProvider = Provider<MarketplaceService>((ref) {
  if (CrewConfig.isConfigured) {
    return SupabaseMarketplaceService(
      ensureInitialized: SupabaseBootstrap.ensureInitialized,
      clientGetter: () => SupabaseBootstrap.clientOrNull,
    );
  }
  return const UnconfiguredMarketplaceService();
});

final marketplaceRepositoryProvider = Provider<MarketplaceRepository>((ref) {
  return MarketplaceRepository(
    programRepository: ref.watch(programRepositoryProvider),
    marketplaceService: ref.watch(marketplaceServiceProvider),
    db: ref.watch(databaseProvider),
  );
});

final backupRepositoryProvider = FutureProvider<BackupRepository>((ref) async {
  final db = ref.watch(databaseProvider);
  final preferences = await SharedPreferences.getInstance();
  final progressRepository = await ref.watch(progressRepositoryProvider.future);
  final supplementRepository = await ref.watch(
    supplementRepositoryProvider.future,
  );
  final docsDir = await getApplicationDocumentsDirectory();
  final databaseFile = File(p.join(docsDir.path, 'fitness_tracker.sqlite'));

  return BackupRepository(
    database: db,
    databaseFile: databaseFile,
    preferences: preferences,
    progressRepository: progressRepository,
    supplementRepository: supplementRepository,
    archiveService: BackupArchiveService(),
    driveService: GoogleDriveBackupService(),
  );
});

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerThirdPartyLicenses();
  if (CrewConfig.isConfigured) {
    try {
      await SupabaseBootstrap.ensureInitialized().timeout(
        const Duration(seconds: 4),
      );
    } catch (_) {
      // Offline or misconfigured backend must never block app launch.
    }
  }
  // Fire-and-forget: a stuck or failing plugin call here must never block
  // the first frame, which is what dismisses the native splash screen.
  unawaited(DailyWorkoutAlarmService().initialize());

  runApp(
    ProviderScope(child: const FitnessTrackerApp(needsRestoreCheck: null)),
  );
}
