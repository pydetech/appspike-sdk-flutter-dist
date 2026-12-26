# Changelog

## 1.5.1

- New: `AppSpike.deviceContext()` returns the install's device context,
  synchronously. Its `appSpikeId` is the AppSpike ID, the random ID AppSpike
  assigned to this install: null until the launch's first successful
  initialize. Send it when asking AppSpike to delete or export the
  install's data.
- Remote Config starts loading the config stored on the device at the
  app's first Remote Config call (getting `AppSpikeRemoteConfig.instance`
  included) or at `AppSpike.instance.initialize`, whichever comes first,
  in the background. Reads never wait for it: until it has loaded they
  give the defaults set in this launch.
- `AppSpike.instance.initialize` returns its result only once the stored
  config has loaded, whatever the result (success, failure or a rejected
  key), so a read after awaiting it serves the stored config.
- `ensureInitialized()` completes when the stored config has loaded and
  waits neither for a session nor for `initialize`. Before `initialize`,
  `activate()`, `setDefaults`, `setCustomSignals`, `setConfigSettings`,
  `reset()` and the fetch calls go to the native SDK as after it.
- A fetch with no session tries the network itself, as Firebase's does:
  `fetch()` and `fetchAndActivate()` outside the minimum fetch interval
  join the native SDK's running initialize attempt or start one at once,
  so a fetch made once the network is back succeeds without the
  session-ready listener (which stays). When that attempt fails, the
  fetch fails with a `RemoteConfigFetchException` saying why; after a
  rejected API key it fails at once without trying. A fetch made before
  `initialize` waits for it, at most the fetch timeout.
- Only a server's answer that asks to slow down starts the fetch backoff.
  A lost connection or a timeout no longer does, so a fetch can succeed as
  soon as the network is back.
- On iOS, a fetch after the app version or build, the iOS version, the
  locale or the AppSpike app changed goes to the network, also inside the
  minimum fetch interval or the backoff.
- New: the iOS build ships an Apple privacy manifest. It declares no
  tracking, "other data types" (the AppSpike ID and the device's details)
  for app functionality, not linked to the user, and the use of
  `UserDefaults`.
- Wraps the native AppSpike SDK 1.5.1.

## 1.5.0

- **Offline start.** A failed `AppSpike.instance.initialize` is no longer
  the end of it. The native SDK retries it by itself: 2 s after the first
  failure, then doubling, at most about every 5 minutes. It also tries at
  once when the device reports the network is back. iOS needs nothing for
  this. On Android it needs Android 7 or later and an app that already
  holds the `ACCESS_NETWORK_STATE` permission (the SDK adds no permission),
  and otherwise the timer alone drives the retries. When a retry gets a
  session, every module starts with it, without a restart. An API key the
  server rejects, or an empty key, is not retried. The `InitResultError`
  message says which case applies.
- Every `initialize` call now goes to the native SDK. A call while an
  attempt runs joins it, a call while the SDK waits for its next retry
  starts an attempt at once, and a call once a session exists returns
  success at once. Modules passed to a later call start too.
- New: `AppSpike.instance.isSessionReady`, and
  `AppSpike.instance.addOnSessionReadyListener(listener)`, which runs the
  listener once when a session exists (also when a background retry got
  it). It returns a `SessionReadyListenerRegistration` whose `remove()`
  cancels it. Fetch Remote Config from it after an offline start.
- Remote Config serves the last activated config stored on the device
  before any session. The Dart copy is filled from it as soon as it has
  loaded after `initialize`. `ensureInitialized()` completes when the
  stored config has loaded and never waits for a session.
- Before a session, `fetch()` and `fetchAndActivate()` inside the minimum
  fetch interval succeed at once. Outside it, during the failure backoff,
  they are throttled at once. Both are as after a session. Otherwise they
  wait while an initialize attempt is running. They fetch once it gets a
  session, and fail when it fails. With no attempt running they fail at
  once with a `RemoteConfigFetchException` saying no session exists yet,
  and they are not run later. `lastFetchStatus` does not change.
  `activate()`, `setDefaults`, `setCustomSignals`, `setConfigSettings` and
  `reset` work as after a session.
- `AppSpikeModule` gains `onRegistered()`, with a default body, and is now
  a mixin class: a custom module can `with AppSpikeModule`. **Breaking for
  custom modules:** a class that `implements AppSpikeModule` gets no default
  and must add `Future<void> onRegistered() async {}`, or switch to
  `with AppSpikeModule`.
- **Changed, as in Firebase:** the minimum fetch interval is checked before
  the failure backoff, so a `fetch()` inside it succeeds during the backoff
  too. `fetchAndActivate()` activates only after its own fetch succeeded:
  when the backoff refuses the fetch, it throws a
  `RemoteConfigThrottledException` and activates nothing. Call `activate()`
  to use the values an earlier fetch stored.
- Wraps the native AppSpike SDK 1.5.0.

## 1.4.5

- Re-vendored native binaries at 1.4.5: iOS XCFrameworks and Android AARs.
- The vendored iOS binaries no longer carry documentation text from the
  native build, so the published plugin ships no internal references in
  any file, compiled ones included.
- No public API changes and no behaviour changes — both native public
  surfaces are identical to 1.4.4.

## 1.4.4

- Re-vendored native binaries at 1.4.4: iOS XCFrameworks and Android AARs.
- The shipped native artifacts no longer carry internal build metadata: the
  iOS Swift modules are built under a neutral package name, and the Android
  AARs are published from a documentation-stripped source tree.
- No public API changes and no behaviour changes — the native public surface
  is identical to 1.4.3.

## 1.4.3

- Re-vendored native binaries at 1.4.3: iOS XCFrameworks and Android AARs.
  An organisation that has never published a config now fetches
  successfully with an empty template instead of failing — `fetch` and
  `fetchAndActivate` complete, `lastFetchStatus` becomes `success`, and
  the defaults you set remain in effect.
- A fetch that fails now leaves the Dart mirror in step with the native
  SDK: `lastFetchStatus` reports `failure` (or `throttled`) instead of
  keeping its pre-fetch value, so an app whose very first fetch fails no
  longer reads as "never fetched".
- Android: a throw inside the plugin's coroutine scope is reported back
  to Dart as a channel error instead of crashing the app and leaving
  every later call's `Future` pending forever.
- iOS: the `lastFetchStatus` wire names are written out in the bridge
  rather than derived from the native enum's raw values.
- No public API changes.

## 1.4.2

- Re-vendored native binaries at 1.4.2: iOS XCFrameworks and Android AARs.
  The published Kotlin Multiplatform klibs the Android artifacts are built
  from no longer embed absolute build paths.
- **Android consumers now need `compileSdk` 36** — the vendored AARs declare
  it as their minimum compile SDK, and the plugin declares it too. Raise
  `compileSdk` in your app's `android/app/build.gradle` if it is lower.
- No functional changes: the public API and native behaviour are identical
  to 1.4.1.

## 1.4.1

- A fetch issued inside the minimum fetch interval is now a **silent
  success**: it returns normally from cache instead of throwing
  `RemoteConfigThrottledException`, and leaves `lastFetchTime` and
  `lastFetchStatus` untouched, matching Firebase Remote Config.
  `RemoteConfigThrottledException` is now raised only while the client is
  backing off after consecutive fetch failures.
- `RemoteConfigThrottledException.throttleEndTime` is now **populated**.
  The native layer reports the end of the backoff window machine-readably,
  so apps can schedule a retry at or after it rather than parsing the prose
  message. It remains nullable, and `null` still means
  "unknown, back off on your own".
- `RemoteConfigValue`'s public constructor now matches
  `firebase_remote_config` exactly:
  `RemoteConfigValue(List<int>? value, ValueSource source)` over UTF-8
  bytes, with `null` meaning "no value" and malformed bytes replaced
  rather than thrown on. **Source-breaking** for code that constructed
  `RemoteConfigValue` from a `String`; the accessors
  (`asString`/`asBool`/`asInt`/`asDouble`/`source`) and reading values
  through `AppSpikeRemoteConfig` are unchanged.
- `reset()` now also resets `lastFetchTime`. It previously kept the
  previous fetch's timestamp while `lastFetchStatus` correctly dropped to
  `noFetchYet`.
- Re-vendored native binaries at 1.4.1: iOS XCFrameworks and Android AARs.
  Flutter skipped 1.4.0 — the Android 1.4.0 artifacts shipped the new
  public config-update types obfuscated, which 1.4.1 fixes.

## 1.3.5

- Re-vendored native binaries at 1.3.5: iOS XCFrameworks and Android AARs.
  No functional changes; the Android artifacts published to Maven Central no
  longer include source jars.

## 1.3.4

- Re-vendored native binaries at 1.3.4: iOS XCFrameworks and Android AARs.
  iOS frameworks no longer ship non-public interface files (private/package
  swiftinterface, ABI descriptors, sourceinfo).

## 1.3.3

- Re-vendored native binaries at 1.3.3: iOS XCFrameworks and Android AARs.
  Collection (JSON array/map) default values now serialize identically on
  iOS and Android.

## 1.3.2

- The server endpoint is no longer configurable: `AppSpike.initialize` does
  not take a `baseUrl` parameter anymore and always talks to the AppSpike
  production service.
- Re-vendored native binaries at 1.3.2: iOS XCFrameworks and Android AARs
  (the Android AARs were previously stale at 1.1.3), so the SDK reports its
  real version to the server.
- Sample app: on-screen API key entry, a "Bypass Cache & Activate" control,
  and a dedicated screen listing every key/value with its source.

## 1.2.2

- Re-vendored the iOS frameworks from the 1.2.2 native release, where the
  Remote Config module was renamed to `AppSpikeSDKRemoteConfig`. This
  fixes the module/class name collision in the generated Swift interface
  at the source, so the interim interface patch and the pod testability
  workaround are removed.

## 1.2.1

- Native-wrapper architecture: the plugin now bridges the native AppSpike
  Remote Config SDKs (bundled iOS XCFramework + Android AAR) over platform
  channels, instead of a pure-Dart implementation. The fetch/evaluation/
  persistence engine runs in the compiled native code; the Dart layer
  exposes the Firebase-compatible public API and mirrors the activated
  snapshot for synchronous getters.
- Native binaries are vendored inside the plugin, so consumers need no
  authenticated Maven repository or framework download.
- Supported platforms: **iOS 15+ and Android** (minSdk 24, Kotlin 2.3.20+).
- `RemoteConfigValue` matches Firebase's Flutter surface
  (`asString`/`asBool`/`asInt`/`asDouble` + `source`; no bytes accessor).
