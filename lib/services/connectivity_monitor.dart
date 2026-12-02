import 'dart:async';

import 'package:flutter/services.dart';

/// Reactive connectivity abstraction used by the sync engine and Crew UI so
/// queued offline workouts/reactions flush automatically when internet returns.
abstract class ConnectivityMonitor {
  Future<bool> get isOnline;
  Stream<bool> get onConnectivityChanged;
  void dispose();
}

/// Platform-backed [ConnectivityMonitor] talking to Android's native
/// `ConnectivityManager` channels. Falls back safely to online + empty stream
/// when the native plugin is unavailable (e.g., widget tests or desktop).
class PlatformConnectivityMonitor implements ConnectivityMonitor {
  static const MethodChannel _methodChannel = MethodChannel(
    'com.fourandhalf.fitness_tracker/connectivity/methods',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.fourandhalf.fitness_tracker/connectivity/events',
  );

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  StreamSubscription<dynamic>? _nativeSubscription;
  bool _listeningNative = false;
  bool _nativeVerifiedAvailable = false;
  bool _nativeUnavailable = false;
  bool _disposed = false;
  bool? _lastEmitted;

  @override
  Future<bool> get isOnline async {
    if (_disposed) return false;
    if (_nativeUnavailable) return true;
    try {
      final result = await _methodChannel.invokeMethod<bool>('getIsOnline');
      _nativeVerifiedAvailable = true;
      return result ?? true;
    } on MissingPluginException {
      _nativeUnavailable = true;
      return true;
    } on PlatformException {
      _nativeUnavailable = true;
      return true;
    }
  }

  @override
  Stream<bool> get onConnectivityChanged {
    if (!_disposed && !_nativeUnavailable && !_listeningNative) {
      _listeningNative = true;
      if (_nativeVerifiedAvailable) {
        _subscribeToEventChannel();
      } else {
        unawaited(_probeAndSubscribe());
      }
    }
    return _controller.stream;
  }

  Future<void> _probeAndSubscribe() async {
    if (_disposed || _nativeUnavailable) return;
    try {
      await _methodChannel.invokeMethod<bool>('getIsOnline');
      _nativeVerifiedAvailable = true;
    } on MissingPluginException {
      _nativeUnavailable = true;
      return;
    } on PlatformException {
      _nativeUnavailable = true;
      return;
    }

    if (_disposed || _nativeUnavailable) return;
    _subscribeToEventChannel();
  }

  void _subscribeToEventChannel() {
    if (_disposed || _nativeUnavailable || _nativeSubscription != null) return;
    try {
      _nativeSubscription = _eventChannel
          .receiveBroadcastStream()
          .map((event) => event == true)
          .distinct()
          .listen(
            (online) {
              if (_disposed || _controller.isClosed) return;
              if (_lastEmitted == online) return;
              _lastEmitted = online;
              _controller.add(online);
            },
            onError: (_) {
              // Ignore missing/platform channel errors in test/desktop envs.
            },
          );
    } on MissingPluginException {
      _nativeUnavailable = true;
      _nativeSubscription = null;
    } on PlatformException {
      _nativeUnavailable = true;
      _nativeSubscription = null;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final sub = _nativeSubscription;
    _nativeSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel().catchError((_) {}));
    }
    if (!_controller.isClosed) {
      unawaited(_controller.close());
    }
  }
}

/// Deterministic in-memory [ConnectivityMonitor] for unit and widget tests.
class FakeConnectivityMonitor implements ConnectivityMonitor {
  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  bool _online;
  bool _disposed = false;

  FakeConnectivityMonitor({bool initialOnline = true})
    : _online = initialOnline;

  @override
  Future<bool> get isOnline async => _online;

  @override
  Stream<bool> get onConnectivityChanged => _controller.stream;

  void setOnline(bool online) {
    if (_disposed || _online == online) return;
    _online = online;
    if (!_controller.isClosed) {
      _controller.add(online);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (!_controller.isClosed) {
      unawaited(_controller.close());
    }
  }
}
