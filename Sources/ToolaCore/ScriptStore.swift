import Foundation

private final class ScriptStoreFileCoordinator: @unchecked Sendable {
    private let lock = NSRecursiveLock()

    func sync<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

public struct ScriptStore: Sendable {
    public let rootURL: URL
    private static let fileCoordinator = ScriptStoreFileCoordinator()

    private var scriptsURL: URL {
        rootURL.appendingPathComponent("scripts", isDirectory: true)
    }

    private var directoriesURL: URL {
        scriptsURL.appendingPathComponent("folders.json", isDirectory: false)
    }

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public func loadScripts() throws -> [Script] {
        try Self.fileCoordinator.sync {
            try ensureScriptsDirectory()
            let directories = try FileManager.default.contentsOfDirectory(
                at: scriptsURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )

            return try directories.compactMap { directory in
                let values = try directory.resourceValues(forKeys: [.isDirectoryKey])
                guard values.isDirectory == true else { return nil }
                return try loadScript(at: directory)
            }
            .sorted { lhs, rhs in
                if lhs.manifest.favorite != rhs.manifest.favorite {
                    return lhs.manifest.favorite && !rhs.manifest.favorite
                }
                return lhs.manifest.updatedAt > rhs.manifest.updatedAt
            }
        }
    }

    public func loadDirectories() throws -> [String] {
        try Self.fileCoordinator.sync {
            try ensureScriptsDirectory()
            guard FileManager.default.fileExists(atPath: directoriesURL.path) else {
                return []
            }
            let data = try Data(contentsOf: directoriesURL)
            return try JSONDecoder.toola.decode([String].self, from: data)
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
    }

    @discardableResult
    public func createDirectory(path: String) throws -> String {
        try Self.fileCoordinator.sync {
            let normalized = normalizedDirectoryPath(path)
            guard !normalized.isEmpty else { return "" }
            var directories = try loadDirectories()
            if !directories.contains(normalized) {
                directories.append(normalized)
                try saveDirectories(directories)
            }
            return normalized
        }
    }

    @discardableResult
    public func deleteDirectory(path: String) throws -> [Script] {
        try Self.fileCoordinator.sync {
            let normalized = normalizedDirectoryPath(path)
            let deletedScripts = try loadScripts().filter { $0.manifest.folderPath == normalized }
            for script in deletedScripts {
                try deleteScript(id: script.id)
            }
            let directories = try loadDirectories().filter { $0 != normalized }
            try saveDirectories(directories)
            return deletedScripts
        }
    }

    @discardableResult
    public func renameDirectory(path: String, newPath: String) throws -> [Script] {
        try Self.fileCoordinator.sync {
            let oldPath = normalizedDirectoryPath(path)
            let renamedPath = normalizedDirectoryPath(newPath)
            guard !oldPath.isEmpty, !renamedPath.isEmpty, oldPath != renamedPath else { return [] }

            var directories = try loadDirectories().filter { $0 != oldPath }
            if !directories.contains(renamedPath) {
                directories.append(renamedPath)
            }
            try saveDirectories(directories)

            let scriptsToMove = try loadScripts().filter { $0.manifest.folderPath == oldPath }
            for script in scriptsToMove {
                var moved = script
                moved.manifest.folderPath = renamedPath
                try saveScript(moved)
            }
            return scriptsToMove
        }
    }

    public func searchScripts(query: String) throws -> [Script] {
        try Self.fileCoordinator.sync {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return try loadScripts() }
            let needle = trimmed.lowercased()
            return try loadScripts().filter { script in
                script.manifest.name.lowercased().contains(needle)
                    || script.manifest.description.lowercased().contains(needle)
                    || script.manifest.tags.contains { $0.lowercased().contains(needle) }
                    || script.code.lowercased().contains(needle)
            }
        }
    }

    @discardableResult
    public func createScript(
        name: String,
        template: String = ScriptTemplates.blank.code,
        permissions: [Permission] = [],
        folderPath: String = ""
    ) throws -> Script {
        try Self.fileCoordinator.sync {
            try createScript(
                name: name,
                id: UUID().uuidString,
                template: template,
                permissions: permissions,
                folderPath: folderPath
            )
        }
    }

    public func createScript(
        name: String,
        id: String,
        template: String = ScriptTemplates.blank.code,
        permissions: [Permission] = [],
        folderPath: String = ""
    ) throws -> Script {
        try Self.fileCoordinator.sync {
            let manifest = ScriptManifest(
                id: id,
                name: name,
                description: "",
                permissions: permissions,
                folderPath: folderPath
            )
            let script = Script(
                manifest: manifest,
                code: template,
                directoryURL: directoryURL(for: manifest.id)
            )
            try saveScript(script)
            return script
        }
    }

    public func saveScript(_ script: Script) throws {
        try Self.fileCoordinator.sync {
            try ensureScriptsDirectory()
            var saved = script
            saved.manifest.updatedAt = Date()
            let directory = directoryURL(for: saved.id)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let manifestData = try JSONEncoder.toola.encode(saved.manifest)
            try manifestData.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
            try saved.code.write(
                to: directory.appendingPathComponent(saved.manifest.entry),
                atomically: true,
                encoding: .utf8
            )
        }
    }

    public func deleteScript(id: String) throws {
        try Self.fileCoordinator.sync {
            guard !ScriptTemplates.defaultDemoScriptIDs.contains(id) else { return }
            let directory = directoryURL(for: id)
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
        }
    }

    @discardableResult
    public func duplicateScript(id: String) throws -> Script {
        try Self.fileCoordinator.sync {
            let original = try loadScript(at: directoryURL(for: id))
            let now = Date()
            var manifest = original.manifest
            manifest.id = UUID().uuidString
            manifest.name = "\(original.manifest.name) Copy"
            manifest.createdAt = now
            manifest.updatedAt = now
            let duplicate = Script(
                manifest: manifest,
                code: original.code,
                directoryURL: directoryURL(for: manifest.id)
            )
            try saveScript(duplicate)
            return duplicate
        }
    }

    @discardableResult
    public func seedTemplatesIfNeeded() throws -> [Script] {
        try Self.fileCoordinator.sync {
            try createDirectory(path: "Demo")
            let existingScripts = try loadScripts()
            let existingByID = Dictionary(uniqueKeysWithValues: existingScripts.map { ($0.id, $0) })
            var existingDemoByName: [String: Script] = [:]
            for script in existingScripts where script.manifest.folderPath == "Demo" {
                existingDemoByName[script.manifest.name.lowercased(), default: script] = script
            }

            return try ScriptTemplates.all.map { template in
                let matched = existingByID[template.id] ?? existingDemoByName[template.name.lowercased()]
                var manifest = ScriptManifest(
                    id: template.id,
                    name: template.name,
                    description: template.description,
                    createdAt: matched?.manifest.createdAt ?? Date(),
                    permissions: template.permissions,
                    tags: template.tags,
                    favorite: matched?.manifest.favorite ?? false,
                    folderPath: "Demo"
                )
                manifest.entry = matched?.manifest.entry ?? manifest.entry
                let script = Script(
                    manifest: manifest,
                    code: template.code,
                    directoryURL: directoryURL(for: template.id)
                )
                if let matched, matched.id != template.id {
                    try deleteScript(id: matched.id)
                }
                try saveScript(script)
                return script
            }
        }
    }

    private func loadScript(at directory: URL) throws -> Script {
        let manifestURL = directory.appendingPathComponent("manifest.json")
        let manifestData = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder.toola.decode(ScriptManifest.self, from: manifestData)
        let codeURL = directory.appendingPathComponent(manifest.entry)
        let code = (try? String(contentsOf: codeURL, encoding: .utf8)) ?? ""
        return Script(manifest: manifest, code: code, directoryURL: directory)
    }

    private func directoryURL(for id: String) -> URL {
        scriptsURL.appendingPathComponent(id, isDirectory: true)
    }

    private func ensureScriptsDirectory() throws {
        try FileManager.default.createDirectory(at: scriptsURL, withIntermediateDirectories: true)
    }

    private func saveDirectories(_ directories: [String]) throws {
        try ensureScriptsDirectory()
        let unique = Array(Set(directories.map(normalizedDirectoryPath).filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let data = try JSONEncoder.toola.encode(unique)
        try data.write(to: directoriesURL, options: .atomic)
    }

    private func normalizedDirectoryPath(_ path: String) -> String {
        path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "/")
    }
}

public struct ScriptTemplate: Equatable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var code: String
    public var permissions: [Permission]
    public var tags: [String]
}

public enum ScriptTemplates {
    public static let defaultDemoScriptIDs = Set(all.map(\.id))

    public static let blank = ScriptTemplate(
        id: "blank",
        name: "Blank Script",
        description: "Start from an empty script.",
        code: "console.log(\"Hello Toola\")",
        permissions: [],
        tags: []
    )

    public static let cleanClipboard = ScriptTemplate(
        id: "demo-clean-clipboard",
        name: "Clean Clipboard",
        description: "Trim whitespace from clipboard text.",
        code: """
        const text = $clipboard.text || ""
        $clipboard.text = text.trim()
        console.log("Cleaned clipboard text")
        $ui.toast("Clipboard cleaned")
        """,
        permissions: [.clipboard, .ui],
        tags: ["text", "clipboard"]
    )

    public static let apiProbe = ScriptTemplate(
        id: "demo-api-probe",
        name: "API Probe",
        description: "Fetch JSON from a public endpoint.",
        code: """
        const response = $http.get("https://httpbin.org/json")
        console.log(response)
        """,
        permissions: [.network],
        tags: ["network"]
    )

    public static let storageNote = ScriptTemplate(
        id: "demo-storage-note",
        name: "Storage Note",
        description: "Save and read a small value.",
        code: """
        $storage.set("lastRun", new Date().toISOString())
        console.log($storage.get("lastRun"))
        """,
        permissions: [.storage],
        tags: ["storage"]
    )

    public static let deviceDemo = ScriptTemplate(
        id: "demo-device",
        name: "Device Demo",
        description: "Read safe device information.",
        code: """
        console.log("Info: " + JSON.stringify($device.info))
        console.log("SSID: " + $device.ssid)
        console.log("Network type: " + $device.networkType)
        console.log("Space: " + JSON.stringify($device.space))
        $device.taptic(0)
        console.log("WLAN: " + $device.wlanAddress)
        console.log("Dark mode: " + $device.isDarkMode)
        console.log("iPhone X: " + $device.isIphoneX)
        console.log("iPhone Plus: " + $device.isIphonePlus)
        console.log("iPad: " + $device.isIpad)
        console.log("iPad Pro: " + $device.isIpadPro)
        console.log("Touch ID: " + $device.hasTouchID)
        console.log("Face ID: " + $device.hasFaceID)
        console.log("VoiceOver: " + $device.isVoiceOverOn)
        """,
        permissions: [.device],
        tags: ["foundation", "device"]
    )

    public static let appDemo = ScriptTemplate(
        id: "demo-app",
        name: "App Demo",
        description: "Use app helpers and local events.",
        code: """
        console.log("Theme: " + $app.theme)
        console.log("Min SDK: " + $app.minSDKVer)
        console.log("Min OS: " + $app.minOSVer)
        console.log("Info: " + JSON.stringify($app.info))
        console.log("Idle timer: " + $app.idleTimerDisabled)
        console.log("Close API: " + typeof $app.close)
        console.log("Debugging: " + $app.isDebugging)
        console.log("Env: " + $app.env + " / " + $env.app)
        console.log("Widget index: " + $app.widgetIndex)
        console.log("Rotate disabled: " + $app.rotateDisabled)
        console.log("Open URL: " + $app.openURL("toola://demo"))
        console.log("Open browser: " + $app.openBrowser({ url: "https://example.com" }))
        console.log("Preview API: " + typeof $app.preview)
        console.log("Run script: " + $app.runScript("Target Script"))
        $app.listen({
          refresh: function(value) {
            console.log("Notified: " + value)
          }
        })
        $app.notify({ name: "refresh", object: "demo" })
        $app.tips("Hello from Toola")
        """,
        permissions: [.ui],
        tags: ["foundation", "app"]
    )

    public static let systemExportDemo = ScriptTemplate(
        id: "demo-system-export",
        name: "System Export Demo",
        description: "Export text to the Files app.",
        code: """
        console.log("Brightness: " + $system.brightness)
        console.log("Volume: " + $system.volume)
        console.log("Call API: " + typeof $system.call)
        console.log("SMS API: " + typeof $system.sms)
        console.log("Mail API: " + typeof $system.mailto)
        console.log("FaceTime API: " + typeof $system.facetime)
        $system.exportToFiles({
          name: "toola-report.txt",
          text: "Generated by Toola",
          handler: function(result) {
            console.log("Exported: " + result.success)
          }
        })
        """,
        permissions: [.file],
        tags: ["foundation", "system", "files"]
    )

    public static let networkDemo = ScriptTemplate(
        id: "demo-network",
        name: "Network Demo",
        description: "Run GET, POST, and download requests.",
        code: """
        console.log("Proxy: " + JSON.stringify($network.proxy_settings))
        console.log($http.get("https://httpbin.org/get"))
        $http.post({
          url: "https://httpbin.org/post",
          body: { tool: "Toola" },
          handler: function(resp) {
            console.log(resp.data)
          }
        })
        $http.download({
          url: "https://httpbin.org/bytes/8",
          handler: function(resp) {
            console.log("Downloaded: " + resp.data.length)
          }
        })
        """,
        permissions: [.network],
        tags: ["foundation", "network"]
    )

    public static let wdaDemo = ScriptTemplate(
        id: "demo-wda",
        name: "WDA Demo",
        description: "Control an already-running WebDriverAgent session.",
        code: """
        console.log("WDA URL: " + $wda.baseURL)
        $wda.configure({ baseURL: "http://localhost:8100" })
        var sessionId = $wda.start({ bundleId: "com.example.Target" })
        console.log("WDA session: " + sessionId)
        $wda.open({ sleep: 500 })
        var snapshot = $wda.snapshot({ excludedAttributes: ["visible", "accessible", "focused"] })
        console.log("Snapshot root: " + snapshot.type)
        $wda.tap({ x: 120, y: 320 })
        var button = $wda.waitUntilExists("name", "Continue", { timeout: 5000, interval: 300 })
        if (button) {
          console.log("Element: " + button.id)
          button.tap()
          $wda.input("hello from Toola")
        }
        $wda.close()
        $wda.stop()
        """,
        permissions: [.wda],
        tags: ["foundation", "wda", "automation"]
    )

    public static let cacheDemo = ScriptTemplate(
        id: "demo-cache",
        name: "Cache Demo",
        description: "Store JSON-compatible cache values.",
        code: """
        $cache.set("profile", { name: "Toola", count: 1 })
        console.log(JSON.stringify($cache.get("profile")))
        $cache.setAsync({
          key: "asyncProfile",
          value: { ok: true },
          handler: function(ok) {
            console.log("setAsync: " + ok)
          }
        })
        $cache.getAsync({
          key: "profile",
          handler: function(value) {
            console.log("Async: " + JSON.stringify(value))
          }
        })
        $cache.remove("profile")
        $cache.removeAsync({
          key: "asyncProfile",
          handler: function() {
            console.log("removeAsync")
          }
        })
        $cache.clear()
        $cache.clearAsync({
          handler: function() {
            console.log("clearAsync")
          }
        })
        """,
        permissions: [.storage],
        tags: ["foundation", "cache"]
    )

    public static let keychainDemo = ScriptTemplate(
        id: "demo-keychain",
        name: "Keychain Demo",
        description: "Store a small secret by domain.",
        code: """
        $keychain.set("token", "demo-secret", "demo")
        console.log($keychain.get("token", "demo"))
        console.log(JSON.stringify($keychain.keys("demo")))
        console.log($keychain.remove("token", "demo"))
        console.log($keychain.clear("demo"))
        """,
        permissions: [.keychain],
        tags: ["foundation", "keychain"]
    )

    public static let threadDemo = ScriptTemplate(
        id: "demo-thread",
        name: "Thread Demo",
        description: "Schedule work during the script run.",
        code: """
        $thread.main(function() {
          console.log("main")
        })
        $thread.background({
          delay: 0.01,
          handler: function() {
            console.log("background")
          }
        })
        var task = $delay(0.01, function() {
          console.log("delay")
        })
        var canceled = $delay(0.01, function() {
          console.log("not printed")
        })
        canceled.cancel()
        $wait(0.01).then(function() {
          console.log("wait")
        })
        var timer = $timer.schedule({
          interval: 0.01,
          handler: function() {
            console.log("tick")
            timer.invalidate()
          }
        })
        """,
        permissions: [],
        tags: ["foundation", "thread"]
    )

    public static let clipboardDemo = ScriptTemplate(
        id: "demo-clipboard",
        name: "Clipboard Demo",
        description: "Read and write clipboard text helpers.",
        code: """
        $clipboard.text = "Call 123-456-7890 or visit https://example.com and email hi@example.com on 2026-07-02"
        $clipboard.image = "aW1hZ2U="
        $clipboard.items = [{ type: "public.plain-text", value: "item" }]
        console.log(JSON.stringify($clipboard.phoneNumbers))
        console.log($clipboard.phoneNumber)
        console.log(JSON.stringify($clipboard.links))
        console.log($clipboard.link)
        console.log(JSON.stringify($clipboard.emails))
        console.log($clipboard.email)
        console.log(JSON.stringify($clipboard.dates))
        console.log($clipboard.date)
        console.log($clipboard.image)
        console.log($clipboard.items.length)
        $clipboard.setTextLocalOnly("local clipboard text")
        $clipboard.set({ type: "public.plain-text", value: "typed clipboard text" })
        $clipboard.copy({ text: "copied clipboard text", locally: true })
        console.log($clipboard.text)
        $clipboard.clear()
        console.log($clipboard.text === "")
        """,
        permissions: [.clipboard],
        tags: ["foundation", "clipboard"]
    )

    public static let all: [ScriptTemplate] = [
        apiProbe,
        storageNote,
        cleanClipboard,
        clipboardDemo,
        threadDemo,
        keychainDemo,
        cacheDemo,
        wdaDemo,
        networkDemo,
        systemExportDemo,
        appDemo,
        deviceDemo
    ]
}
