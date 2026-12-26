import 'dart:async';

import 'package:flutter/services.dart' show ServicesBinding;

import '../core/appspike_module.dart';
import 'config_update_listener_registration.dart';
import 'exceptions.dart';
import 'internal/remote_config_platform.dart';
import 'remote_config_settings.dart';
import 'remote_config_status.dart';
import 'remote_config_update.dart';
import 'remote_config_value.dart';

class AppSpikeRemoteConfig with AppSpikeModule {
  AppSpikeRemoteConfig._();

  static final AppSpikeRemoteConfig _instance = AppSpikeRemoteConfig._();

  static AppSpikeRemoteConfig get instance => _instance.._startLoad();

  final RemoteConfigPlatform _platform = RemoteConfigPlatform.instance;

  final StreamController<RemoteConfigUpdate> _updateController =
      StreamController<RemoteConfigUpdate>.broadcast();
  StreamSubscription<Set<String>>? _updateSubscription;

  Map<String, RemoteConfigValue> _values = <String, RemoteConfigValue>{};
  DateTime _lastFetchTime = DateTime.fromMillisecondsSinceEpoch(0);
  RemoteConfigFetchStatus _lastFetchStatus = RemoteConfigFetchStatus.noFetchYet;
  RemoteConfigSettings _settings = RemoteConfigSettings.defaults();

  Future<_LoadFailure?>? _load;

  int _loadGeneration = 0;

  @override
  Future<void> onRegistered() async {
    _listenForUpdates();
    await _startLoad();
  }

  @override
  Future<void> onSessionReady() async {
    _listenForUpdates();
    _applyState(await _platform.ensureInitialized());
  }

  Future<void> ensureInitialized() async {
    final failure = await _awaitLoad();
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  DateTime get lastFetchTime {
    _startLoad();
    return _lastFetchTime;
  }

  RemoteConfigFetchStatus get lastFetchStatus {
    _startLoad();
    return _lastFetchStatus;
  }

  RemoteConfigSettings get settings {
    _startLoad();
    return _settings;
  }

  Future<void> setConfigSettings(
    RemoteConfigSettings remoteConfigSettings,
  ) async {
    unawaited(_startLoad());
    _applyState(
      await _platform.setConfigSettings(
        fetchTimeoutSeconds: remoteConfigSettings.fetchTimeout.inSeconds,
        minimumFetchIntervalSeconds:
            remoteConfigSettings.minimumFetchInterval.inSeconds,
      ),
    );
  }

  Future<void> setDefaults(Map<String, dynamic> defaultParameters) async {
    _listenForUpdates();
    unawaited(_startLoad());
    final defaults = <String, Object?>{};
    for (final entry in defaultParameters.entries) {
      final value = entry.value;
      if (value == null) continue;
      defaults[entry.key] = value is String ? value : value.toString();
    }
    _applyState(await _platform.setDefaults(defaults));
  }

  Future<void> setCustomSignals(Map<String, Object?> customSignals) async {
    unawaited(_startLoad());
    final signals = <String, String?>{};
    for (final entry in customSignals.entries) {
      final value = entry.value;
      if (value != null && value is! String && value is! num) {
        throw ArgumentError.value(
          value,
          'customSignals',
          'values must be String, num, or null',
        );
      }
      signals[entry.key] = value?.toString();
    }
    await _platform.setCustomSignals(signals);
  }

  Future<void> fetch({Duration? minimumFetchInterval}) async {
    unawaited(_startLoad());
    _applyState(
      await _mirroringFailures(
        () => _platform.fetch(
          minimumFetchIntervalSeconds: minimumFetchInterval?.inSeconds,
        ),
      ),
    );
  }

  Future<bool> activate() async {
    _listenForUpdates();
    unawaited(_startLoad());
    final result = await _platform.activate();
    _applyState(result.state);
    return result.updated;
  }

  Future<bool> fetchAndActivate() async {
    _listenForUpdates();
    unawaited(_startLoad());
    final result = await _mirroringFailures(_platform.fetchAndActivate);
    _applyState(result.state);
    return result.updated;
  }

  RemoteConfigValue getValue(String key) {
    _startLoad();
    return _values[key] ?? RemoteConfigValue.static();
  }

  String getString(String key) => getValue(key).asString();

  bool getBool(String key) => getValue(key).asBool();

  int getInt(String key) => getValue(key).asInt();

  double getDouble(String key) => getValue(key).asDouble();

  Map<String, RemoteConfigValue> getAll() {
    _startLoad();
    return Map<String, RemoteConfigValue>.unmodifiable(_values);
  }

  Set<String> getKeysByPrefix(String prefix) {
    _startLoad();
    return _values.keys.where((key) => key.startsWith(prefix)).toSet();
  }

  Stream<RemoteConfigUpdate> get onConfigUpdated {
    _startLoad();
    return _updateController.stream;
  }

  ConfigUpdateListenerRegistration addOnConfigUpdateListener(
    void Function(RemoteConfigUpdate update) listener,
  ) {
    _startLoad();
    final subscription = _updateController.stream.listen(listener);
    return ConfigUpdateListenerRegistration(() {
      // ignore: unawaited_futures, discarded_futures
      subscription.cancel();
    });
  }

  Future<void> reset() async {
    _listenForUpdates();
    unawaited(_startLoad());
    _applyState(await _platform.reset());
  }

  Future<_LoadFailure?> _startLoad() {
    return _load ??= _loadStoredConfig();
  }

  Future<_LoadFailure?> _awaitLoad() async {
    final joined = _load != null;
    final failure = await _startLoad();
    if (failure != null &&
        joined &&
        failure.error is! RemoteConfigFetchException) {
      return _startLoad();
    }
    return failure;
  }

  Future<_LoadFailure?> _loadStoredConfig() async {
    final generation = _loadGeneration;
    try {
      final state = await _platform.ensureInitialized();
      if (generation == _loadGeneration) _applyState(state);
      return null;
    } catch (error, stackTrace) {
      if (generation == _loadGeneration) _load = null;
      return (error: error, stackTrace: stackTrace);
    }
  }

  void _listenForUpdates() {
    if (_updateSubscription != null || !_bindingExists()) return;
    _updateSubscription = _platform.configUpdates.listen(_onNativeUpdate);
  }

  static bool _bindingExists() {
    try {
      ServicesBinding.instance;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _applyState(RemoteConfigState state) {
    _values = state.values;
    _lastFetchStatus = state.lastFetchStatus;
    final lastFetchTimeMillis = state.lastFetchTimeMillis;
    if (lastFetchTimeMillis != null) {
      _lastFetchTime = DateTime.fromMillisecondsSinceEpoch(lastFetchTimeMillis);
    }
    _settings = RemoteConfigSettings(
      fetchTimeout: Duration(seconds: state.fetchTimeoutSeconds),
      minimumFetchInterval: Duration(
        seconds: state.minimumFetchIntervalSeconds,
      ),
    );
  }

  Future<T> _mirroringFailures<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on RemoteConfigFetchException {
      await _refreshMirror();
      rethrow;
    }
  }

  Future<void> _refreshMirror() async {
    try {
      _applyState(await _platform.getState());
    } catch (_) {}
  }

  Future<void> _onNativeUpdate(Set<String> updatedKeys) async {
    _applyState(await _platform.getState());
    if (updatedKeys.isNotEmpty) {
      _updateController.add(RemoteConfigUpdate(updatedKeys));
    }
  }
}

typedef _LoadFailure = ({Object error, StackTrace stackTrace});

Future<void> loadStoredRemoteConfig() =>
    AppSpikeRemoteConfig._instance._awaitLoad();

Future<void> resetRemoteConfigForTesting() async {
  final remoteConfig = AppSpikeRemoteConfig._instance;
  final subscription = remoteConfig._updateSubscription;
  remoteConfig
    .._loadGeneration += 1
    .._load = null
    .._updateSubscription = null
    .._values = <String, RemoteConfigValue>{}
    .._lastFetchTime = DateTime.fromMillisecondsSinceEpoch(0)
    .._lastFetchStatus = RemoteConfigFetchStatus.noFetchYet
    .._settings = RemoteConfigSettings.defaults();
  await subscription?.cancel();
}
