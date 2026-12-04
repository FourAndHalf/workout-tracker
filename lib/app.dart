import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'core/widgets/app_logo.dart';
import 'core/widgets/splash_reveal.dart';
import 'data/repositories/backup_repository.dart';
import 'data/repositories/program_repository.dart';
import 'features/crew/crew_providers.dart';
import 'features/onboarding/restore_gate_screen.dart';
import 'features/program/program_providers.dart';
import 'main.dart';
import 'router.dart';

class AppStartupConfig {
  final bool needsRestoreCheck;
  final ThemeMode themeMode;
  final String? selectedProgramId;

  const AppStartupConfig({
    required this.needsRestoreCheck,
    required this.themeMode,
    required this.selectedProgramId,
  });
}

Future<AppStartupConfig> loadAppStartupConfig({
  ProgramRepository? programRepository,
}) async {
  try {
    final preferences = await SharedPreferences.getInstance().timeout(
      const Duration(seconds: 3),
    );
    final selectedProgramId = programRepository != null
        ? await programRepository.reconcileLegacyInstallIfNeeded(
            preferences,
            selectedProgramKey: selectedProgramPreferenceKey,
          )
        : preferences.getString(selectedProgramPreferenceKey);
    return AppStartupConfig(
      needsRestoreCheck:
          !(preferences.getBool(BackupRepository.firstLaunchRestoreCheckKey) ??
              false),
      themeMode: parseThemeMode(preferences.getString(themeModePreferenceKey)),
      selectedProgramId: selectedProgramId,
    );
  } catch (_) {
    // A platform preference failure must not keep Android's native splash up.
    return const AppStartupConfig(
      needsRestoreCheck: false,
      themeMode: ThemeMode.dark,
      selectedProgramId: null,
    );
  }
}

class FitnessTrackerApp extends StatefulWidget {
  /// A non-null value keeps the lightweight synchronous path used by tests
  /// and embedded callers. Production passes null to bootstrap after runApp.
  final bool? needsRestoreCheck;

  const FitnessTrackerApp({super.key, this.needsRestoreCheck = false});

  @override
  State<FitnessTrackerApp> createState() => _FitnessTrackerAppState();
}

class _FitnessTrackerAppState extends State<FitnessTrackerApp> {
  late final Future<AppStartupConfig>? _startup =
      widget.needsRestoreCheck == null ? loadAppStartupConfig() : null;

  @override
  Widget build(BuildContext context) {
    if (_startup != null) {
      return FutureBuilder<AppStartupConfig>(
        future: _startup,
        builder: (context, snapshot) {
          final config = snapshot.data;
          if (config == null) return const _StartupLoadingApp();
          return ProviderScope(
            overrides: [
              initialThemeModeProvider.overrideWithValue(config.themeMode),
              initialProgramIdProvider.overrideWithValue(
                config.selectedProgramId,
              ),
            ],
            child: _ConfiguredFitnessTrackerApp(
              needsRestoreCheck: config.needsRestoreCheck,
            ),
          );
        },
      );
    }

    return _ConfiguredFitnessTrackerApp(
      needsRestoreCheck: widget.needsRestoreCheck!,
    );
  }
}

class _StartupLoadingApp extends StatelessWidget {
  const _StartupLoadingApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fitness',
      theme: AppTheme.darkTheme,
      debugShowCheckedModeBanner: false,
      home: const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppLogo(size: 96),
              SizedBox(height: 24),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConfiguredFitnessTrackerApp extends ConsumerStatefulWidget {
  final bool needsRestoreCheck;

  const _ConfiguredFitnessTrackerApp({required this.needsRestoreCheck});

  @override
  ConsumerState<_ConfiguredFitnessTrackerApp> createState() =>
      _ConfiguredFitnessTrackerAppState();
}

class _ConfiguredFitnessTrackerAppState
    extends ConsumerState<_ConfiguredFitnessTrackerApp>
    with WidgetsBindingObserver {
  late bool _needsRestoreCheck = widget.needsRestoreCheck;
  bool _reconciledThisSession = false;
  StreamSubscription<bool>? _connectivitySub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectivitySub = ref
        .read(connectivityMonitorProvider)
        .onConnectivityChanged
        .listen((online) {
          if (online) {
            unawaited(_onConnectivityRestored());
          }
        });
    if (!_needsRestoreCheck) {
      unawaited(_reconcileLegacyInstall());
    }
    unawaited(_flushCrewOutbox());
  }

  Future<void> _reconcileLegacyInstall() async {
    if (_reconciledThisSession) return;
    _reconciledThisSession = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      final repo = ref.read(programRepositoryProvider);
      final reconciledId = await repo.reconcileLegacyInstallIfNeeded(
        preferences,
        selectedProgramKey: selectedProgramPreferenceKey,
      );
      if (!mounted || reconciledId == null) return;
      final currentSelected = ref.read(selectedProgramIdProvider);
      if (currentSelected != reconciledId) {
        await ref
            .read(selectedProgramIdProvider.notifier)
            .select(reconciledId);
      }
      ref.invalidate(availableProgramsProvider);
      ref.invalidate(currentProgramProvider);
      ref.invalidate(trackProgressProvider);
      ref.invalidate(nextWorkoutDayProvider);
    } catch (_) {
      // Keep startup resilient if preferences or DB are unavailable.
    }
  }

  @override
  void dispose() {
    unawaited(_connectivitySub?.cancel());
    _connectivitySub = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_flushCrewOutbox());
    }
  }

  Future<void> _onConnectivityRestored() async {
    try {
      final result = await ref
          .read(crewSyncServiceProvider)
          .flushPending(ignoreBackoff: true);
      if (mounted && result.uploadedCount > 0) {
        await ref.read(crewProvider.notifier).load(flushOutbox: false);
      }
    } catch (_) {
      // Transient error: sync engine schedules backoff retries automatically.
    }
  }

  Future<void> _flushCrewOutbox() async {
    try {
      await ref.read(crewSyncServiceProvider).flushPending();
    } catch (_) {
      // Offline or unconfigured: outbox retries on reconnect or next resume.
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    if (_needsRestoreCheck) {
      return MaterialApp(
        title: 'Fitness',
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        debugShowCheckedModeBanner: false,
        home: RestoreGateScreen(
          onDone: () {
            setState(() => _needsRestoreCheck = false);
            unawaited(_reconcileLegacyInstall());
          },
        ),
      );
    }

    return MaterialApp.router(
      title: 'Fitness',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: appRouter,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        final theme = Theme.of(context);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemOverlayStyle(theme.brightness, context.colors),
          child: SplashReveal(child: child!),
        );
      },
    );
  }
}
