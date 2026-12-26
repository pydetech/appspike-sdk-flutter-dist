import AppSpikeSDKCore
import AppSpikeSDKRemoteConfig
import Flutter
import Foundation

public class AppspikeRemoteConfigPlugin: NSObject, FlutterPlugin {
    private let remoteConfig = AppSpikeRemoteConfig.shared
    private var updatesSink: FlutterEventSink?
    private var updateRegistration: ConfigUpdateListenerRegistration?
    private let sessionReadyHandler = SessionReadyStreamHandler()

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = AppspikeRemoteConfigPlugin()
        let channel = FlutterMethodChannel(
            name: "dev.appspike/remote_config",
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(instance, channel: channel)

        let events = FlutterEventChannel(
            name: "dev.appspike/remote_config/updates",
            binaryMessenger: registrar.messenger()
        )
        events.setStreamHandler(instance)

        let sessionReady = FlutterEventChannel(
            name: "dev.appspike/remote_config/session_ready",
            binaryMessenger: registrar.messenger()
        )
        sessionReady.setStreamHandler(instance.sessionReadyHandler)
    }

    public func handle(
        _ call: FlutterMethodCall,
        result: @escaping FlutterResult
    ) {
        let arguments = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "initialize":
            initialize(arguments, result)
        case "ensureInitialized":
            ensureInitialized(result)
        case "setDefaults":
            let defaults = arguments["defaults"] as? [String: Any] ?? [:]
            remoteConfig.setDefaults(defaults)
            result(self.stateMap())
        case "setConfigSettings":
            let timeout = doubleValue(arguments["fetchTimeoutSeconds"]) ?? 60
            let interval =
                doubleValue(arguments["minimumFetchIntervalSeconds"]) ?? 43_200
            remoteConfig.configSettings = RemoteConfigSettings(
                minimumFetchInterval: interval,
                fetchTimeout: timeout
            )
            result(self.stateMap())
        case "setCustomSignals":
            setCustomSignals(arguments, result)
        case "fetch":
            fetch(arguments, result)
        case "activate":
            activate(result)
        case "fetchAndActivate":
            fetchAndActivate(result)
        case "getState":
            result(self.stateMap())
        case "reset":
            remoteConfig.reset()
            result(self.stateMap())
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Method handlers

    private func initialize(
        _ arguments: [String: Any],
        _ result: @escaping FlutterResult
    ) {
        let apiKey = arguments["apiKey"] as? String ?? ""
        registerUpdateListener()
        AppSpike.shared.initialize(
            apiKey: apiKey,
            modules: [remoteConfig]
        ) { initResult in
            DispatchQueue.main.async {
                switch initResult {
                case .success:
                    result(withDeviceContext(["status": "success"]))
                case .error(let message):
                    result(
                        withDeviceContext(["status": "error", "message": message])
                    )
                }
            }
        }
    }

    private func ensureInitialized(_ result: @escaping FlutterResult) {
        Task {
            do {
                try await remoteConfig.ensureInitialized()
                DispatchQueue.main.async { result(self.stateMap()) }
            } catch {
                DispatchQueue.main.async {
                    result(self.fetchError(error))
                }
            }
        }
    }

    private func setCustomSignals(
        _ arguments: [String: Any],
        _ result: @escaping FlutterResult
    ) {
        let signals = arguments["signals"] as? [String: Any] ?? [:]
        let builder = CustomSignals.Builder()
        for (key, value) in signals {
            builder.put(key: key, value: value is NSNull ? nil : "\(value)")
        }
        let customSignals = builder.build()
        Task {
            do {
                try await remoteConfig.setCustomSignals(customSignals)
                DispatchQueue.main.async { result(withDeviceContext([:])) }
            } catch {
                DispatchQueue.main.async {
                    result(self.fetchError(error))
                }
            }
        }
    }

    private func fetch(
        _ arguments: [String: Any],
        _ result: @escaping FlutterResult
    ) {
        let override = doubleValue(arguments["minimumFetchIntervalSeconds"])
        Task {
            do {
                if let override {
                    try await remoteConfig.fetch(
                        withExpirationDuration: override
                    )
                } else {
                    // Native 1.4.1 exposes a distinct no-argument `fetch()`
                    // that honors `configSettings.minimumFetchInterval`
                    // (Firebase parity), so the interval no longer has to be
                    // read out and passed back in.
                    try await remoteConfig.fetch()
                }
                DispatchQueue.main.async { result(self.stateMap()) }
            } catch {
                DispatchQueue.main.async {
                    result(self.fetchError(error))
                }
            }
        }
    }

    private func activate(_ result: @escaping FlutterResult) {
        Task {
            let updated = await remoteConfig.activate()
            DispatchQueue.main.async {
                result(self.stateMap(updated: updated))
            }
        }
    }

    private func fetchAndActivate(_ result: @escaping FlutterResult) {
        Task {
            do {
                // The two steps of the native `fetchAndActivate()`, for
                // `activate()`'s own answer to whether values changed. A
                // failed fetch, throttled included, throws here and
                // activates nothing, as on Android.
                try await remoteConfig.fetch()
                let updated = await remoteConfig.activate()
                DispatchQueue.main.async {
                    result(self.stateMap(updated: updated))
                }
            } catch {
                DispatchQueue.main.async {
                    result(self.fetchError(error))
                }
            }
        }
    }

    // MARK: - Serialization

    private func stateMap(updated: Bool? = nil) -> [String: Any] {
        var values: [String: Any] = [:]
        for (key, value) in remoteConfig.allConfigValues() {
            values[key] = [
                "value": value.stringValue,
                "source": sourceName(value.source),
            ]
        }
        var map: [String: Any] = [
            "values": values,
            "lastFetchTimeMillis":
                Int(
                    (remoteConfig.lastFetchTime?.timeIntervalSince1970 ?? 0)
                        * 1000
                ),
            "lastFetchStatus": statusName(remoteConfig.lastFetchStatus),
            "fetchTimeoutSeconds":
                Int(remoteConfig.configSettings.fetchTimeout),
            "minimumFetchIntervalSeconds":
                Int(remoteConfig.configSettings.minimumFetchInterval),
        ]
        if let updated {
            map["updated"] = updated
        }
        return withDeviceContext(map)
    }

    private func statusName(_ status: RemoteConfigFetchStatus) -> String {
        switch status {
        case .success: return "SUCCESS"
        case .failure: return "FAILURE"
        case .throttled: return "THROTTLED"
        case .noFetchYet: return "NO_FETCH_YET"
        @unknown default: return "NO_FETCH_YET"
        }
    }

    private func sourceName(_ source: RemoteConfigSource) -> String {
        switch source {
        case .remote: return "remote"
        case .default: return "default"
        case .static: return "static"
        }
    }

    private func throttleEndTimeMillis(
        _ error: RemoteConfigThrottledError
    ) -> Int64 {
        return Int64(error.throttleEndTimeInterval * 1000)
    }

    private func fetchError(_ error: Error) -> FlutterError {
        if let throttled = error as? RemoteConfigThrottledError {
            return FlutterError(
                code: "throttled",
                message: throttled.message,
                details: withDeviceContext([
                    "throttleEndTimeMillis":
                        NSNumber(value: throttleEndTimeMillis(throttled))
                ])
            )
        }
        let message =
            (error as? RemoteConfigFetchError)?.message
            ?? error.localizedDescription
        return FlutterError(
            code: "fetch_failed",
            message: message,
            details: withDeviceContext([:])
        )
    }

    private func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    // MARK: - Config update listener

    private func registerUpdateListener() {
        guard updateRegistration == nil else { return }
        // Native 1.4.1 reshaped this to Firebase's two-argument completion
        // `(RemoteConfigUpdate?, Error?)`, under the
        // `remoteConfigUpdateCompletion:` label. The error arm never fires
        // in this version — a failing fetch throws to the `fetch` caller
        // instead — and the Flutter event channel carries changed keys only,
        // so a nil update is simply not forwarded.
        updateRegistration = remoteConfig.addOnConfigUpdateListener(
            remoteConfigUpdateCompletion: { [weak self] update, _ in
                guard let update else { return }
                DispatchQueue.main.async {
                    self?.updatesSink?(Array(update.updatedKeys))
                }
            }
        )
    }
}

extension AppspikeRemoteConfigPlugin: FlutterStreamHandler {
    public func onListen(
        withArguments arguments: Any?,
        eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
        updatesSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        updatesSink = nil
        return nil
    }
}

final class SessionReadyStreamHandler: NSObject, FlutterStreamHandler {
    private var registration: SessionReadyListenerRegistration?

    func onListen(
        withArguments arguments: Any?,
        eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
        registration?.remove()
        registration = AppSpike.shared.addOnSessionReadyListener {
            DispatchQueue.main.async { events(withDeviceContext([:])) }
        }
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        registration?.remove()
        registration = nil
        return nil
    }
}

func withDeviceContext(_ answer: [String: Any]) -> [String: Any] {
    let context = AppSpike.shared.deviceContext()
    var map = answer
    map["deviceContext"] = [
        "deviceId": context.appSpikeId as Any? ?? NSNull(),
        "appId": context.appId as Any? ?? NSNull(),
        "platform": context.platform,
        "appVersion": context.appVersion as Any? ?? NSNull(),
        "appBuild": context.appBuild as Any? ?? NSNull(),
        "country": context.country as Any? ?? NSNull(),
        "language": context.language as Any? ?? NSNull(),
    ]
    return map
}
