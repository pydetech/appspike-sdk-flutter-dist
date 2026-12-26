import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, immutable;

@immutable
final class SessionDeviceContext {
  const SessionDeviceContext({
    required this.appSpikeId,
    required this.appId,
    required this.platform,
    required this.appVersion,
    required this.appBuild,
    required this.country,
    required this.language,
  });

  final String? appSpikeId;

  final String? appId;

  final String platform;

  final String? appVersion;

  final String? appBuild;

  final String? country;

  final String? language;

  @override
  bool operator ==(Object other) =>
      other is SessionDeviceContext &&
      other.appSpikeId == appSpikeId &&
      other.appId == appId &&
      other.platform == platform &&
      other.appVersion == appVersion &&
      other.appBuild == appBuild &&
      other.country == country &&
      other.language == language;

  @override
  int get hashCode => Object.hash(
    appSpikeId,
    appId,
    platform,
    appVersion,
    appBuild,
    country,
    language,
  );

  @override
  String toString() =>
      'SessionDeviceContext(appSpikeId: $appSpikeId, '
      'appId: $appId, platform: $platform, appVersion: $appVersion, '
      'appBuild: $appBuild, country: $country, language: $language)';
}

SessionDeviceContext deviceContextBeforeSession() => SessionDeviceContext(
  appSpikeId: null,
  appId: null,
  platform: switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    final other => other.name.toLowerCase(),
  },
  appVersion: null,
  appBuild: null,
  country: null,
  language: null,
);

SessionDeviceContext? deviceContextFromWire(
  Object? answer,
  String fallbackPlatform,
) {
  if (answer is! Map) return null;
  final context = answer['deviceContext'];
  if (context is! Map) return null;
  String? field(String name) {
    final value = context[name];
    return value is String ? value : null;
  }

  return SessionDeviceContext(
    appSpikeId: field('deviceId'),
    appId: field('appId'),
    platform: field('platform') ?? fallbackPlatform,
    appVersion: field('appVersion'),
    appBuild: field('appBuild'),
    country: field('country'),
    language: field('language'),
  );
}
