import Foundation

public protocol ToolaCacheStore: Sendable {
    func value(key: String, scriptId: String) throws -> String?
    func setValue(_ value: String, key: String, scriptId: String) throws
    func removeValue(key: String, scriptId: String) throws
    func clear(scriptId: String) throws
}

public final class InMemoryCacheStore: ToolaCacheStore, @unchecked Sendable {
    private var values: [String: String] = [:]
    private let lock = NSLock()

    public init() {}

    public func value(key: String, scriptId: String) throws -> String? {
        lock.withLock {
            values[storageKey(scriptId: scriptId, key: key)]
        }
    }

    public func setValue(_ value: String, key: String, scriptId: String) throws {
        lock.withLock {
            values[storageKey(scriptId: scriptId, key: key)] = value
        }
    }

    public func removeValue(key: String, scriptId: String) throws {
        lock.withLock {
            _ = values.removeValue(forKey: storageKey(scriptId: scriptId, key: key))
        }
    }

    public func clear(scriptId: String) throws {
        lock.withLock {
            values = values.filter { !$0.key.hasPrefix("\(scriptId)::") }
        }
    }

    private func storageKey(scriptId: String, key: String) -> String {
        "\(scriptId)::\(key)"
    }
}

public protocol ToolaKeychainStore: Sendable {
    func set(_ value: String, key: String, domain: String) throws -> Bool
    func get(key: String, domain: String) throws -> String?
    func remove(key: String, domain: String) throws -> Bool
    func clear(domain: String) throws -> Bool
    func keys(domain: String) throws -> [String]
}

public final class InMemoryKeychainStore: ToolaKeychainStore, @unchecked Sendable {
    private var values: [String: String] = [:]
    private let lock = NSLock()

    public init() {}

    public func set(_ value: String, key: String, domain: String) throws -> Bool {
        lock.withLock {
            values[storageKey(domain: domain, key: key)] = value
        }
        return true
    }

    public func get(key: String, domain: String) throws -> String? {
        lock.withLock {
            values[storageKey(domain: domain, key: key)]
        }
    }

    public func remove(key: String, domain: String) throws -> Bool {
        lock.withLock {
            values.removeValue(forKey: storageKey(domain: domain, key: key)) != nil
        }
    }

    public func clear(domain: String) throws -> Bool {
        lock.withLock {
            values = values.filter { !$0.key.hasPrefix("\(domain)::") }
        }
        return true
    }

    public func keys(domain: String) throws -> [String] {
        lock.withLock {
            values.keys
                .filter { $0.hasPrefix("\(domain)::") }
                .map { String($0.dropFirst(domain.count + 2)) }
                .sorted()
        }
    }

    private func storageKey(domain: String, key: String) -> String {
        "\(domain)::\(key)"
    }
}

public protocol ToolaDeviceInfoProvider: Sendable {
    var infoJSON: String { get }
    var networkType: Int { get }
    var spaceJSON: String { get }
    var wlanAddress: String { get }
    var isDarkMode: Bool { get }
    var isIphoneX: Bool { get }
    var isIphonePlus: Bool { get }
    var isIpad: Bool { get }
    var isIpadPro: Bool { get }
    var hasTouchID: Bool { get }
    var hasFaceID: Bool { get }
    var isVoiceOverOn: Bool { get }
    func taptic(level: Int)
}

public struct StaticDeviceInfoProvider: ToolaDeviceInfoProvider {
    public init() {}

    public var infoJSON: String {
        #"{"model":"iPhone","language":"en","version":"0","name":"Toola","screen":{"width":0,"height":0,"scale":1,"orientation":1},"battery":{"state":0,"level":0}}"#
    }

    public var networkType: Int { 0 }
    public var spaceJSON: String { #"{"disk":{"free":{"bytes":0,"string":"0 B"},"total":{"bytes":0,"string":"0 B"}},"memory":{"free":{"bytes":0,"string":"0 B"},"total":{"bytes":0,"string":"0 B"}}}"# }
    public var wlanAddress: String { "" }
    public var isDarkMode: Bool { false }
    public var isIphoneX: Bool { false }
    public var isIphonePlus: Bool { false }
    public var isIpad: Bool { false }
    public var isIpadPro: Bool { false }
    public var hasTouchID: Bool { false }
    public var hasFaceID: Bool { false }
    public var isVoiceOverOn: Bool { false }
    public func taptic(level: Int) {}
}

public protocol ToolaSystemActions: Sendable {
    var brightness: Double { get set }
    var volume: Double { get set }
    func open(url: String) -> Bool
    func preview(imageBase64: String) -> Bool
    func exportToFiles(name: String, text: String?, data: String?) -> Bool
}

public final class NoopSystemActions: ToolaSystemActions, @unchecked Sendable {
    public var brightness: Double = 0
    public var volume: Double = 0

    public init() {}

    public func open(url: String) -> Bool {
        false
    }

    public func preview(imageBase64: String) -> Bool {
        false
    }

    public func exportToFiles(name: String, text: String?, data: String?) -> Bool {
        true
    }
}

public protocol ToolaScriptRunner: Sendable {
    func scriptCode(name: String) -> String?
}

public struct NoopScriptRunner: ToolaScriptRunner {
    public init() {}

    public func scriptCode(name: String) -> String? {
        nil
    }
}

public struct ToolaAppInfo: Equatable, Sendable {
    public var theme: String
    public var minSDKVer: String
    public var minOSVer: String
    public var bundleID: String
    public var version: String
    public var build: String
    public var idleTimerDisabled: Bool
    public var isDebugging: Bool
    public var env: Int
    public var widgetIndex: Int
    public var rotateDisabled: Bool

    public init(
        theme: String = "auto",
        minSDKVer: String = "1.0.0",
        minOSVer: String = "16.0",
        bundleID: String = "com.local.Toola",
        version: String = "1.0.0",
        build: String = "1",
        idleTimerDisabled: Bool = false,
        isDebugging: Bool = false,
        env: Int = 0,
        widgetIndex: Int = -1,
        rotateDisabled: Bool = false
    ) {
        self.theme = theme
        self.minSDKVer = minSDKVer
        self.minOSVer = minOSVer
        self.bundleID = bundleID
        self.version = version
        self.build = build
        self.idleTimerDisabled = idleTimerDisabled
        self.isDebugging = isDebugging
        self.env = env
        self.widgetIndex = widgetIndex
        self.rotateDisabled = rotateDisabled
    }

    public var infoJSON: String {
        let object = [
            "bundleID": bundleID,
            "version": version,
            "build": build
        ]
        guard
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let json = String(data: data, encoding: .utf8)
        else {
            return #"{"bundleID":"com.local.Toola","version":"1.0.0","build":"1"}"#
        }
        return json
    }
}

public protocol ToolaScheduler: Sendable {
    func drain()
}

public struct ImmediateScheduler: ToolaScheduler {
    public init() {}
    public func drain() {}
}

extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
