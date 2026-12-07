import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Result of starting the embedded Go core.
public enum CoreStartResult: Sendable {
    case ready(CoreEndpoint)
    case failed(String)
}

/// Starts/stops the Go core through the C bridge exported by cmd/tvcore/ios.go.
/// The bridge lives in libmydouyin_core.a linked into this target.
public enum CoreRuntime {
    public static func dataDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("core", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func cacheDir() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("core", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var deviceId: String {
        let defaults = UserDefaults.standard
        if let stored = defaults.string(forKey: "core.deviceId") { return stored }
        let id = "ios-tv-\(UUID().uuidString)"
        defaults.set(id, forKey: "core.deviceId")
        return id
    }

    private static var deviceName: String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return "iOS"
        #endif
    }

    public static func start(systemProxy: String = "") -> CoreStartResult {
        let data = dataDir()
        let cache = cacheDir()
        let config = CoreStartConfig(
            deviceId: deviceId,
            deviceName: deviceName,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.94",
            systemProxy: systemProxy,
            enableRemoteWeb: true,
        )
        guard let configJSON = try? String(data: CoreJson.encoder.encode(config), encoding: .utf8) else {
            return .failed("无法序列化内核配置")
        }
        let raw: String = configJSON.withCString { cfg in
            data.path.withCString { d in
                cache.path.withCString { c in
                    guard let ptr = mydouyin_start_core(d, c, cfg) else { return "" }
                    defer { mydouyin_free_string(ptr) }
                    return String(cString: ptr)
                }
            }
        }
        guard let json = raw.data(using: .utf8),
              let endpoint = try? CoreJson.decoder.decode(CoreEndpoint.self, from: json) else {
            return .failed("内核返回了无法解析的结果")
        }
        if !endpoint.error.isEmpty { return .failed(endpoint.error) }
        if endpoint.apiBaseUrl.isEmpty || endpoint.token.isEmpty {
            return .failed("内核未返回 apiBaseUrl / token")
        }
        return .ready(endpoint)
    }

    public static func stop() {
        mydouyin_stop_core()
    }

    public static func trimMemory() {
        mydouyin_trim_memory()
    }
}

// MARK: - C bridge declarations (provided by libmydouyin_core.a)

@_silgen_name("MyDouyinStartCore")
private func mydouyin_start_core(_ dataDir: UnsafePointer<CChar>, _ cacheDir: UnsafePointer<CChar>, _ configJSON: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?

@_silgen_name("MyDouyinFreeString")
private func mydouyin_free_string(_ s: UnsafeMutablePointer<CChar>?)

@_silgen_name("MyDouyinStopCore")
private func mydouyin_stop_core()

@_silgen_name("MyDouyinTrimMemory")
private func mydouyin_trim_memory()
