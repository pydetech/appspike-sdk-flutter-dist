import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../remote_config/appspike_remote_config.dart'
    show loadStoredRemoteConfig, resetRemoteConfigForTesting;
import '../remote_config/internal/remote_config_platform.dart';
import 'appspike_module.dart';
import 'session_device_context.dart';
import 'session_ready_listener_registration.dart';

final class AppSpike {
  AppSpike._();

  static final AppSpike instance = AppSpike._();

  final RemoteConfigPlatform _platform = RemoteConfigPlatform.instance;

  final List<AppSpikeModule> _modules = <AppSpikeModule>[];

  final Map<AppSpikeModule, Future<void>> _moduleStarts =
      LinkedHashMap<AppSpikeModule, Future<void>>.identity();

  final List<_SessionReadyEntry> _listeners = <_SessionReadyEntry>[];

  StreamSubscription<Object?>? _sessionReadySubscription;
  Future<void>? _sessionStart;
  bool _sessionReady = false;

  static SessionDeviceContext deviceContext() =>
      RemoteConfigPlatform.instance.deviceContext;

  bool get isSessionReady => _sessionReady;

  Future<InitResult> initialize({
    required String apiKey,
    List<AppSpikeModule> modules = const <AppSpikeModule>[],
  }) async {
    _sessionReadySubscription ??= _platform.sessionReady.listen((event) {
      _platform.acceptDeviceContext(event);
      unawaited(_onSessionReady());
    }, onError: (Object _) {});

    final pending = _platform.initialize(apiKey: apiKey);
    final storedConfig = loadStoredRemoteConfig();

    for (final module in modules) {
      if (_modules.any((known) => identical(known, module))) continue;
      _modules.add(module);
      unawaited(_register(module));
    }

    final result = await pending;
    await storedConfig;
    if (!result.success) {
      return InitResultError(result.message ?? 'Failed to initialize');
    }
    await _onSessionReady();
    await _startModules();
    return const InitResultSuccess();
  }

  SessionReadyListenerRegistration addOnSessionReadyListener(
    void Function() listener,
  ) {
    if (_sessionReady) {
      Zone.current.runGuarded(listener);
      return SessionReadyListenerRegistration(() {});
    }
    final entry = _SessionReadyEntry(
      Zone.current.bindCallbackGuarded(listener),
    );
    _listeners.add(entry);
    return SessionReadyListenerRegistration(() {
      entry.removed = true;
      _listeners.removeWhere((candidate) => identical(candidate, entry));
    });
  }

  Future<void> _register(AppSpikeModule module) async {
    try {
      await module.onRegistered();
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  Future<void> _onSessionReady() => _sessionStart ??= _startSession();

  Future<void> _startSession() async {
    await _startModules();
    _sessionReady = true;
    Timer.run(_runListeners);
  }

  Future<void> _startModules() async {
    for (final module in List<AppSpikeModule>.of(_modules)) {
      await (_moduleStarts[module] ??= _startModule(module));
    }
  }

  Future<void> _startModule(AppSpikeModule module) async {
    try {
      await module.onSessionReady();
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  void _runListeners() {
    final pending = List<_SessionReadyEntry>.of(_listeners);
    _listeners.clear();
    for (final entry in pending) {
      if (entry.removed) continue;
      entry.callback();
    }
  }
}

final class _SessionReadyEntry {
  _SessionReadyEntry(this.callback);

  final void Function() callback;
  bool removed = false;
}

@visibleForTesting
Future<void> resetAppSpikeForTesting() async {
  final appSpike = AppSpike.instance;
  final subscription = appSpike._sessionReadySubscription;
  appSpike
    .._sessionReadySubscription = null
    .._modules.clear()
    .._moduleStarts.clear()
    .._listeners.clear()
    .._sessionStart = null
    .._sessionReady = false;
  appSpike._platform.resetDeviceContextForTesting();
  await subscription?.cancel();
  await resetRemoteConfigForTesting();
}
