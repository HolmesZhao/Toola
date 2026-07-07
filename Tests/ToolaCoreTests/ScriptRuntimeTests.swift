import XCTest
@testable import ToolaCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

final class ScriptRuntimeTests: XCTestCase {
    private var rootURL: URL!

    override func setUpWithError() throws {
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolaRuntimeTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootURL)
    }

    func testRuntimeExposesFoundationSubset() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let script = Script(
            manifest: ScriptManifest(
                id: "foundation-surface",
                name: "Foundation Surface",
                permissions: [.clipboard, .device, .file, .network, .storage, .ui]
            ),
            code: """
            console.log(typeof $device.info)
            console.log(typeof $app.info)
            console.log(typeof $system.exportToFiles)
            console.log(typeof $cache.set)
            console.log(typeof $keychain.set)
            console.log(typeof $thread.main)
            console.log(typeof $delay)
            console.log(typeof $wait)
            console.log(typeof $timer.schedule)
            console.log(typeof $clipboard.clear)
            console.log(typeof $prefs)
            console.log(typeof $l10n)
            console.log(typeof $system.makeIcon)
            console.log(typeof $device.isJailbroken)
            """
        )
        script.manifest.permissions.forEach {
            permissionManager.setDecision(.allowed, scriptId: script.id, permission: $0)
        }

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            result.logs.map(\.message),
            [
                "object",
                "object",
                "function",
                "function",
                "function",
                "function",
                "function",
                "function",
                "function",
                "function",
                "undefined",
                "undefined",
                "undefined",
                "undefined"
            ]
        )
    }

    func testRuntimeCapturesConsoleStorageAndClipboard() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let storage = ToolaStorage(rootURL: rootURL)
        let clipboard = InMemoryClipboard(text: "  hello  ")
        let script = Script(
            manifest: ScriptManifest(
                id: "script-1",
                name: "Runtime",
                permissions: [.clipboard, .storage]
            ),
            code: """
            console.log("start")
            $storage.set("value", "42")
            console.log($storage.get("value"))
            $clipboard.text = $clipboard.text.trim()
            console.log($clipboard.text)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .clipboard)
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .storage)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: storage,
                clipboard: clipboard,
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.map(\.message), ["start", "42", "hello"])
        XCTAssertEqual(clipboard.text, "hello")
    }

    func testRuntimeCacheStoresJSONValues() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let script = Script(
            manifest: ScriptManifest(id: "cache-script", name: "Cache", permissions: [.storage]),
            code: """
            $cache.set("sample", { a: [1, 2], b: "ok" })
            console.log(JSON.stringify($cache.get("sample")))
            $cache.remove("sample")
            console.log($cache.get("sample") === null)
            $cache.set("x", 1)
            $cache.clear()
            console.log($cache.get("x") === null)
            $cache.setAsync({ key: "async", value: { done: true }, handler: function(ok) { console.log(ok) } })
            $cache.getAsync({ key: "async", handler: function(value) { console.log(JSON.stringify(value)) } })
            $cache.removeAsync({ key: "async", handler: function() { console.log("removed") } })
            $cache.clearAsync({ handler: function() { console.log("cleared") } })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .storage)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            result.logs.map(\.message),
            [
                #"{"a":[1,2],"b":"ok"}"#,
                "true",
                "true",
                "true",
                #"{"done":true}"#,
                "removed",
                "cleared"
            ]
        )
    }

    func testRuntimeKeychainUsesDomainNamespaceAndPermission() {
        let runtime = ScriptRuntime()
        let keychain = InMemoryKeychainStore()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let script = Script(
            manifest: ScriptManifest(id: "keychain-script", name: "Keychain", permissions: [.keychain]),
            code: """
            console.log($keychain.set("token", "abc", "demo"))
            console.log($keychain.get("token", "demo"))
            console.log(JSON.stringify($keychain.keys("demo")))
            console.log($keychain.remove("token", "demo"))
            console.log($keychain.get("token", "demo") === null)
            console.log($keychain.clear("demo"))
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .keychain)

        let allowedResult = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                keychainStore: keychain
            )
        )

        XCTAssertTrue(allowedResult.success)
        XCTAssertEqual(
            allowedResult.logs.map(\.message),
            ["true", "abc", #"["token"]"#, "true", "true", "true"]
        )

        let deniedScript = Script(
            manifest: ScriptManifest(id: "denied-keychain", name: "Denied Keychain", permissions: [.keychain]),
            code: #"console.log($keychain.get("token", "demo"))"#
        )
        let deniedResult = runtime.run(
            script: deniedScript,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                keychainStore: keychain
            )
        )

        XCTAssertTrue(deniedResult.logs.contains { $0.level == .permission && $0.message == "Permission denied: keychain" })
    }

    func testRuntimeCapturesThrownErrors() {
        let runtime = ScriptRuntime()
        let script = Script(
            manifest: ScriptManifest(id: "script-1", name: "Error"),
            code: "throw new Error('bad script')"
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertFalse(result.success)
        XCTAssertTrue(result.logs.contains { $0.level == .error && $0.message.contains("bad script") })
    }

    func testRuntimeCallsUIAndHTTPBridges() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        var alerts: [String] = []
        var toasts: [String] = []
        let script = Script(
            manifest: ScriptManifest(
                id: "script-1",
                name: "Bridges",
                permissions: [.ui, .network]
            ),
            code: """
            $ui.alert("Heads up")
            $ui.toast("Saved")
            console.log($http.get("https://example.com/a"))
            console.log($http.post({ url: "https://example.com/b", body: { ok: true } }))
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .ui)
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .network)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                alertHandler: { alerts.append($0) },
                toastHandler: { toasts.append($0) }
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(alerts, ["Heads up"])
        XCTAssertEqual(toasts, ["Saved"])
        XCTAssertTrue(result.logs.contains { $0.message == "GET https://example.com/a" })
        XCTAssertTrue(result.logs.contains { $0.message.contains("POST https://example.com/b") })
    }

    func testRuntimeHTTPObjectHandlersAndDownload() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let script = Script(
            manifest: ScriptManifest(id: "network-script", name: "Network", permissions: [.network]),
            code: """
            console.log($http.get("https://example.com/a"))
            $http.get({ url: "https://example.com/c", handler: function(resp) {
              console.log(resp.data)
            }})
            $http.post({ url: "https://example.com/b", body: { ok: true }, handler: function(resp) {
              console.log(resp.data)
            }})
            $http.download({ url: "https://example.com/file", handler: function(resp) {
              console.log(resp.data.length > 0)
            }})
            console.log(typeof $network.proxy_settings)
            console.log(typeof $http.request)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .network)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient()
            )
        )

        let infoMessages = result.logs.filter { $0.level == .info }.map(\.message)
        XCTAssertTrue(result.success)
        XCTAssertEqual(
            infoMessages,
            [
                "GET https://example.com/a",
                "GET https://example.com/c",
                #"POST https://example.com/b {"ok":true}"#,
                "true",
                "object",
                "undefined"
            ]
        )
    }

    func testRuntimeSystemExportToFilesCallsActionAndHandler() {
        final class FakeSystemActions: ToolaSystemActions, @unchecked Sendable {
            var brightness: Double = 0
            var volume: Double = 0
            var exported: [(name: String, text: String?, data: String?)] = []

            func open(url: String) -> Bool {
                false
            }

            func preview(imageBase64: String) -> Bool {
                false
            }

            func exportToFiles(name: String, text: String?, data: String?) -> Bool {
                exported.append((name: name, text: text, data: data))
                return true
            }
        }

        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let systemActions = FakeSystemActions()
        let script = Script(
            manifest: ScriptManifest(id: "export-script", name: "Export", permissions: [.file]),
            code: """
            const result = $system.exportToFiles({
              name: "report.txt",
              text: "Hello Files",
              handler: function(resp) { console.log(resp.success) }
            })
            console.log(result.success)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .file)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                systemActions: systemActions
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(systemActions.exported.count, 1)
        XCTAssertEqual(systemActions.exported.first?.name, "report.txt")
        XCTAssertEqual(systemActions.exported.first?.text, "Hello Files")
        XCTAssertEqual(result.logs.map(\.message), ["true", "true"])
    }

    func testRuntimeAppURLHelpersCallSystemOpenAction() {
        final class FakeSystemActions: ToolaSystemActions, @unchecked Sendable {
            var brightness: Double = 0
            var volume: Double = 0
            var openedURLs: [String] = []

            func open(url: String) -> Bool {
                openedURLs.append(url)
                return true
            }

            func preview(imageBase64: String) -> Bool {
                false
            }

            func exportToFiles(name: String, text: String?, data: String?) -> Bool {
                false
            }
        }

        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let systemActions = FakeSystemActions()
        let script = Script(
            manifest: ScriptManifest(id: "app-open-script", name: "App Open", permissions: [.device]),
            code: """
            console.log($app.openURL("toola://demo"))
            console.log($app.openBrowser({ url: "https://example.com" }))
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .device)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                systemActions: systemActions
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.map(\.message), ["true", "true"])
        XCTAssertEqual(systemActions.openedURLs, ["toola://demo", "https://example.com"])
    }

    func testRuntimeAppPreviewCallsSystemAction() {
        final class FakeSystemActions: ToolaSystemActions, @unchecked Sendable {
            var brightness: Double = 0
            var volume: Double = 0
            var previews: [String] = []

            func open(url: String) -> Bool {
                false
            }

            func exportToFiles(name: String, text: String?, data: String?) -> Bool {
                false
            }

            func preview(imageBase64: String) -> Bool {
                previews.append(imageBase64)
                return true
            }
        }

        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let systemActions = FakeSystemActions()
        let imageBase64 = "aW1hZ2U="
        let script = Script(
            manifest: ScriptManifest(id: "app-preview-script", name: "App Preview", permissions: [.ui]),
            code: #"console.log($app.preview("\#(imageBase64)"))"#
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .ui)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                systemActions: systemActions
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.map(\.message), ["true"])
        XCTAssertEqual(systemActions.previews, [imageBase64])
    }

    func testRuntimeAppMetadataComesFromEnvironment() {
        let runtime = ScriptRuntime()
        let script = Script(
            manifest: ScriptManifest(id: "app-info-script", name: "App Info"),
            code: """
            console.log($app.theme)
            console.log($app.minSDKVer)
            console.log($app.minOSVer)
            console.log($app.info.bundleID)
            console.log($app.info.version)
            console.log($app.info.build)
            console.log($app.idleTimerDisabled)
            console.log($app.isDebugging)
            console.log($app.env)
            console.log($app.widgetIndex)
            console.log($app.rotateDisabled)
            """
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                appInfo: ToolaAppInfo(
                    theme: "dark",
                    minSDKVer: "2.0.0",
                    minOSVer: "17.0",
                    bundleID: "dev.test.Toola",
                    version: "9.8.7",
                    build: "42",
                    idleTimerDisabled: true,
                    isDebugging: true,
                    env: 8,
                    widgetIndex: 3,
                    rotateDisabled: true
                )
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            result.logs.map(\.message),
            ["dark", "2.0.0", "17.0", "dev.test.Toola", "9.8.7", "42", "true", "true", "8", "3", "true"]
        )
    }

    func testRuntimeAppRunScriptEvaluatesTargetInCurrentContext() {
        final class FakeScriptRunner: ToolaScriptRunner, @unchecked Sendable {
            var requestedScripts: [String] = []

            func scriptCode(name: String) -> String? {
                requestedScripts.append(name)
                guard name == "Target Script" else { return nil }
                return """
                console.log("target start")
                var includedValue = "from target"
                console.log("target end")
                """
            }
        }

        let runtime = ScriptRuntime()
        let runner = FakeScriptRunner()
        let script = Script(
            manifest: ScriptManifest(id: "script-runner", name: "Script Runner"),
            code: """
            console.log("caller start")
            console.log($app.runScript("Target Script"))
            console.log(includedValue)
            console.log($app.runScript("Missing Script"))
            console.log("caller end")
            """
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                scriptRunner: runner
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            result.logs.map(\.message),
            ["caller start", "target start", "target end", "true", "from target", "false", "caller end"]
        )
        XCTAssertEqual(runner.requestedScripts, ["Target Script", "Missing Script"])
    }

    func testRuntimeThreadHelpersDrainCancelableTasks() {
        let runtime = ScriptRuntime()
        let script = Script(
            manifest: ScriptManifest(id: "thread-script", name: "Thread"),
            code: """
            $thread.main(function() { console.log("main") })
            $thread.background({ delay: 0.01, handler: function() { console.log("background") }})
            const task = $delay(0.01, function() { console.log("delay") })
            const canceled = $delay(0.01, function() { console.log("nope") })
            canceled.cancel()
            const timer = $timer.schedule({ interval: 0.01, handler: function() {
              console.log("tick")
              timer.invalidate()
            }})
            """
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.map(\.message), ["main", "background", "delay", "tick"])
    }

    func testRuntimeExposesShortcutInput() {
        let runtime = ScriptRuntime()
        let script = Script(
            manifest: ScriptManifest(id: "shortcut-script", name: "Shortcut"),
            code: """
            console.log($shortcut.input)
            console.log($input)
            """
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                shortcutInput: "hello shortcuts"
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.map(\.message), ["hello shortcuts", "hello shortcuts"])
    }

    func testRuntimeCapturesShortcutResultSeparatelyFromLogs() {
        let runtime = ScriptRuntime()
        let script = Script(
            manifest: ScriptManifest(id: "shortcut-result-script", name: "Shortcut Result"),
            code: """
            console.log("log one")
            $result = { status: "ok", count: 2 }
            console.log("log two")
            """
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.map(\.message), ["log one", "log two"])
        XCTAssertEqual(result.shortcutOutput, #"{"status":"ok","count":2}"#)
    }

    func testRuntimeClipboardHelpersParseTextAndSupportSetters() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let clipboard = InMemoryClipboard()
        let script = Script(
            manifest: ScriptManifest(id: "clipboard-script", name: "Clipboard", permissions: [.clipboard]),
            code: """
            $clipboard.text = "Call 123-456-7890 at https://example.com or hi@example.com on 2026-07-02"
            console.log($clipboard.text)
            console.log(JSON.stringify($clipboard.links))
            console.log($clipboard.link)
            console.log(JSON.stringify($clipboard.emails))
            console.log($clipboard.email)
            console.log(JSON.stringify($clipboard.phoneNumbers))
            console.log($clipboard.phoneNumber)
            console.log(JSON.stringify($clipboard.dates))
            console.log($clipboard.date)
            $clipboard.image = "aW1hZ2U="
            console.log($clipboard.image)
            $clipboard.items = [{ type: "public.plain-text", value: "item" }]
            console.log($clipboard.items.length)
            $clipboard.setTextLocalOnly("local")
            console.log($clipboard.text)
            $clipboard.set({ type: "public.plain-text", value: "typed" })
            console.log($clipboard.text)
            $clipboard.copy({ text: "copied", ttl: 1, locally: true })
            console.log($clipboard.text)
            $clipboard.clear()
            console.log($clipboard.text === "")
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .clipboard)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: clipboard,
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            result.logs.map(\.message),
            [
                "Call 123-456-7890 at https://example.com or hi@example.com on 2026-07-02",
                #"["https://example.com"]"#,
                "https://example.com",
                #"["hi@example.com"]"#,
                "hi@example.com",
                #"["123-456-7890"]"#,
                "123-456-7890",
                #"["2026-07-02"]"#,
                "2026-07-02",
                "aW1hZ2U=",
                "1",
                "local",
                "typed",
                "copied",
                "true"
            ]
        )
    }

    func testRuntimeLogsDeniedPermission() {
        let runtime = ScriptRuntime()
        let script = Script(
            manifest: ScriptManifest(id: "script-1", name: "Denied", permissions: [.clipboard]),
            code: "console.log($clipboard.text)"
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(text: "secret"),
                httpClient: StubHTTPClient()
            )
        )

        XCTAssertTrue(result.logs.contains { $0.level == .permission && $0.message == "Permission denied: clipboard" })
        XCTAssertTrue(result.success)
    }

    func testRuntimeExposesSessionScopedWDAFacade() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-script", name: "WDA", permissions: [.wda]),
            code: """
            var sessionId = $wda.start({ bundleId: "com.example.Target" })
            console.log(sessionId)
            $wda.open()
            $wda.tap({ x: 10, y: 20 })
            var button = $wda.find({ using: "name", value: "Login" })
            console.log(button.id)
            button.tap()
            console.log(button.text())
            $wda.close()
            $wda.stop()
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-1","value":{"sessionId":"session-1"}}"#,
            "POST /session/session-1/element": #"{"value":{"ELEMENT":"element-1","element-6066-11e4-a52e-4f735466cecf":"element-1"}}"#,
            "GET /session/session-1/element/element-1/text": #"{"value":"Login"}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["session-1", "element-1", "Login"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            [
                "POST /session",
                "POST /session/session-1/wda/apps/activate",
                "POST /session/session-1/wda/tap",
                "POST /session/session-1/element",
                "POST /session/session-1/element/element-1/click",
                "GET /session/session-1/element/element-1/text",
                "POST /session/session-1/wda/apps/terminate",
                "DELETE /session/session-1"
            ]
        )
        XCTAssertEqual(wdaClient.requests[0].body, #"{"capabilities":{"browserName":"firefox","bundleId":"com.example.Target","platformName":"iOS"}}"#)
        XCTAssertEqual(wdaClient.requests[1].body, #"{"bundleId":"com.example.Target"}"#)
        XCTAssertEqual(wdaClient.requests[2].body, #"{"x":10,"y":20}"#)
    }

    func testRuntimeLogsEveryWDAFacadeOperation() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-log-script", name: "WDA Logs", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            $wda.open()
            $wda.tap({ x: 10, y: 20 })
            var button = $wda.find({ using: "name", value: "Login" })
            button.tap()
            button.text()
            $wda.close()
            $wda.stop()
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-log","value":{"sessionId":"session-log"}}"#,
            "POST /session/session-log/element": #"{"value":{"ELEMENT":"element-log","element-6066-11e4-a52e-4f735466cecf":"element-log"}}"#,
            "GET /session/session-log/element/element-log/text": #"{"value":"Login"}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        let networkLogs = result.logs.filter { $0.level == .network }.map(\.message)
        XCTAssertEqual(networkLogs.count, 16)
        XCTAssertEqual(networkLogs[0], "WDA $wda.start POST /session started")
        XCTAssertMatches(networkLogs[1], #"^WDA \$wda\.start POST /session finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[2], "WDA $wda.open POST /session/session-log/wda/apps/activate started")
        XCTAssertMatches(networkLogs[3], #"^WDA \$wda\.open POST /session/session-log/wda/apps/activate finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[4], "WDA $wda.tap POST /session/session-log/wda/tap started")
        XCTAssertMatches(networkLogs[5], #"^WDA \$wda\.tap POST /session/session-log/wda/tap finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[6], "WDA $wda.find POST /session/session-log/element started")
        XCTAssertMatches(networkLogs[7], #"^WDA \$wda\.find POST /session/session-log/element finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[8], "WDA $wda.element.tap POST /session/session-log/element/element-log/click started")
        XCTAssertMatches(networkLogs[9], #"^WDA \$wda\.element\.tap POST /session/session-log/element/element-log/click finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[10], "WDA $wda.element.text GET /session/session-log/element/element-log/text started")
        XCTAssertMatches(networkLogs[11], #"^WDA \$wda\.element\.text GET /session/session-log/element/element-log/text finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[12], "WDA $wda.close POST /session/session-log/wda/apps/terminate started")
        XCTAssertMatches(networkLogs[13], #"^WDA \$wda\.close POST /session/session-log/wda/apps/terminate finished in \d+ms$"#)
        XCTAssertEqual(networkLogs[14], "WDA $wda.stop DELETE /session/session-log started")
        XCTAssertMatches(networkLogs[15], #"^WDA \$wda\.stop DELETE /session/session-log finished in \d+ms$"#)
    }

    func testRuntimeOpenAcceptsOptionsWithPostActivateSleep() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-open-options-script", name: "WDA Open Options", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            $wda.open({ bundleId: "com.example.Override", sleep: 1 })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-open","value":{"sessionId":"session-open"}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            [
                "POST /session",
                "POST /session/session-open/wda/apps/activate"
            ]
        )
        XCTAssertEqual(wdaClient.requests[1].body, #"{"bundleId":"com.example.Override"}"#)
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.range(of: #"^WDA \$wda\.open sleep waited in \d+ms$"#, options: .regularExpression) != nil })
    }

    func testRuntimeSupportsRawWDARequestsAndNoSessionRoutes() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-raw-script", name: "WDA Raw", permissions: [.wda]),
            code: """
            console.log($wda.request("GET", "/status", null, { session: false }).value.ready)
            $wda.start({ bundleId: "com.example.Target" })
            console.log($wda.request("GET", "/source").value)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "GET /status": #"{"value":{"ready":true}}"#,
            "POST /session": #"{"sessionId":"session-raw","value":{"sessionId":"session-raw"}}"#,
            "GET /session/session-raw/source": #"{"value":"<App />"}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["true", "<App />"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            ["GET /status", "POST /session", "GET /session/session-raw/source"]
        )
        XCTAssertNil(wdaClient.requests[0].body)
        XCTAssertNil(wdaClient.requests[2].body)
    }

    func testRuntimeSupportsWDASnapshotAsJSONSource() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-snapshot-script", name: "WDA Snapshot", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            var snapshot = $wda.snapshot()
            console.log(snapshot.type)
            console.log(snapshot.children.length)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-snapshot","value":{"sessionId":"session-snapshot"}}"#,
            "GET /session/session-snapshot/source?format=json": #"{"value":{"type":"Application","children":[{"type":"Window"}]}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["Application", "1"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            ["POST /session", "GET /session/session-snapshot/source?format=json"]
        )
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.snapshot GET /session/session-snapshot/source?format=json started") })
    }

    func testRuntimeSupportsWDASnapshotExcludedAttributes() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-snapshot-options-script", name: "WDA Snapshot Options", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            var snapshot = $wda.snapshot({ excludedAttributes: ["visible", "accessible", "focused"] })
            console.log(snapshot.type)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-snapshot-options","value":{"sessionId":"session-snapshot-options"}}"#,
            "GET /session/session-snapshot-options/source?format=json&excluded_attributes=visible%2Caccessible%2Cfocused": #"{"value":{"type":"Application"}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["Application"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            ["POST /session", "GET /session/session-snapshot-options/source?format=json&excluded_attributes=visible%2Caccessible%2Cfocused"]
        )
    }

    func testRuntimeSupportsWDAScreenshotCropOptions() throws {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let screenshot = try makePNGBase64(width: 4, height: 3)
        let script = Script(
            manifest: ScriptManifest(id: "wda-screenshot-crop-script", name: "WDA Screenshot Crop", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            console.log($wda.screenshot({ x: 1, y: 1, width: 2, height: 1 }))
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-screenshot-crop","value":{"sessionId":"session-screenshot-crop"}}"#,
            "GET /session/session-screenshot-crop/screenshot": #"{"value":"\#(screenshot)"}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        let cropped = try XCTUnwrap(result.logs.first(where: { $0.level == .info })?.message)
        XCTAssertEqual(try pngSize(base64: cropped), CGSize(width: 2, height: 1))
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            ["POST /session", "GET /session/session-screenshot-crop/screenshot"]
        )
    }

    func testRuntimeAutoDetectsPointSizedWDAScreenshotCropWhenScaleIsProvided() throws {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let screenshot = try makePNGBase64(width: 4, height: 3)
        let script = Script(
            manifest: ScriptManifest(id: "wda-screenshot-point-crop-script", name: "WDA Screenshot Point Crop", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            console.log($wda.screenshot({ x: 0, y: 0, width: 4, height: 2, scale: 3 }))
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-screenshot-point-crop","value":{"sessionId":"session-screenshot-point-crop"}}"#,
            "GET /session/session-screenshot-point-crop/screenshot": #"{"value":"\#(screenshot)"}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        let cropped = try XCTUnwrap(result.logs.first(where: { $0.level == .info })?.message)
        XCTAssertEqual(try pngSize(base64: cropped), CGSize(width: 4, height: 2))
        XCTAssertTrue(result.logs.contains { $0.message == "WDA screenshot crop original=4x3 rect=0,0,4,2" })
    }

    func testRuntimeSupportsWDASleepWithoutNetworkRequest() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-sleep-script", name: "WDA Sleep", permissions: [.wda]),
            code: """
            console.log($wda.sleep(5))
            console.log($wda.sleep({ seconds: 0.001 }))
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(wdaClient.requests.count, 0)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["true", "true"])
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.range(of: #"^WDA \$wda\.sleep waited in \d+ms$"#, options: .regularExpression) != nil })
    }

    func testRuntimeSupportsConvenienceWDAFindHelpers() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-find-helper-script", name: "WDA Find Helpers", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            console.log($wda.findName("Login").id)
            console.log($wda.findId("primaryButton").id)
            console.log($wda.findXPath("//XCUIElementTypeButton").id)
            console.log($wda.findClassName("XCUIElementTypeCell").id)
            console.log($wda.findPredicate("label == 'OK'").id)
            console.log($wda.findClassChain("**/XCUIElementTypeButton[`label == 'OK'`]").id)
            console.log($wda.findAllName("Item").length)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-find","value":{"sessionId":"session-find"}}"#,
            "POST /session/session-find/element": #"{"value":{"ELEMENT":"element-one","element-6066-11e4-a52e-4f735466cecf":"element-one"}}"#,
            "POST /session/session-find/elements": #"{"value":[{"ELEMENT":"element-a"},{"ELEMENT":"element-b"}]}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), [
            "element-one", "element-one", "element-one", "element-one", "element-one", "element-one", "2"
        ])
        XCTAssertEqual(
            wdaClient.requests.map(\.body),
            [
                #"{"capabilities":{"browserName":"firefox","bundleId":"com.example.Target","platformName":"iOS"}}"#,
                #"{"using":"name","value":"Login"}"#,
                #"{"using":"id","value":"primaryButton"}"#,
                #"{"using":"xpath","value":"//XCUIElementTypeButton"}"#,
                #"{"using":"class name","value":"XCUIElementTypeCell"}"#,
                #"{"using":"predicate string","value":"label == 'OK'"}"#,
                #"{"using":"class chain","value":"**/XCUIElementTypeButton[`label == 'OK'`]"}"#,
                #"{"using":"name","value":"Item"}"#
            ]
        )
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.findName POST /session/session-find/element started") })
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.findAllName POST /session/session-find/elements started") })
    }

    func testRuntimeSupportsWDAInput() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-input-script", name: "WDA Input", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            $wda.input("hello")
            $wda.input({ value: "world" })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-input","value":{"sessionId":"session-input"}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            [
                "POST /session",
                "POST /session/session-input/wda/keys",
                "POST /session/session-input/wda/keys"
            ]
        )
        if wdaClient.requests.count >= 3 {
            XCTAssertEqual(wdaClient.requests[1].body, #"{"value":"hello"}"#)
            XCTAssertEqual(wdaClient.requests[2].body, #"{"value":"world"}"#)
        }
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.input POST /session/session-input/wda/keys started") })
    }

    func testRuntimeSupportsWDAInputAndElementTypeFrequency() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-frequency-script", name: "WDA Frequency", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            $wda.input({ value: "hello", frequency: 3 })
            var field = $wda.findName("Username")
            field.type({ value: "world", frequency: 2 })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-frequency","value":{"sessionId":"session-frequency"}}"#,
            "POST /session/session-frequency/element": #"{"value":{"ELEMENT":"element-frequency","element-6066-11e4-a52e-4f735466cecf":"element-frequency"}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            [
                "POST /session",
                "POST /session/session-frequency/wda/keys",
                "POST /session/session-frequency/element",
                "POST /session/session-frequency/element/element-frequency/value"
            ]
        )
        if wdaClient.requests.count >= 4 {
            XCTAssertEqual(wdaClient.requests[1].body, #"{"frequency":3,"value":"hello"}"#)
            XCTAssertEqual(wdaClient.requests[3].body, #"{"frequency":2,"value":"world"}"#)
        }
    }

    func testRuntimeSupportsAdvancedWDAElementGesturesAndValue() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-gesture-script", name: "WDA Gestures", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            var field = $wda.findName("Username")
            field.doubleTap()
            field.touchAndHold(1.25)
            field.scroll("down")
            field.drag({ fromX: 10, fromY: 20, toX: 30, toY: 40, duration: 0.5 })
            field.swipe({ fromX: 40, fromY: 50, toX: 10, toY: 50 })
            console.log(field.value())
            console.log(JSON.stringify(field.rect()))
            $wda.drag({ fromX: 300, fromY: 469, toX: 100, toY: 469, duration: 0.2 })
            $wda.swipe({ fromX: 100, fromY: 500, toX: 100, toY: 100 })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-gesture","value":{"sessionId":"session-gesture"}}"#,
            "POST /session/session-gesture/element": #"{"value":{"ELEMENT":"element-gesture","element-6066-11e4-a52e-4f735466cecf":"element-gesture"}}"#,
            "GET /session/session-gesture/element/element-gesture/attribute/value": #"{"value":"alice"}"#,
            "GET /session/session-gesture/element/element-gesture/rect": #"{"value":{"x":1,"y":2,"width":3,"height":4}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["alice", #"{"x":1,"y":2,"width":3,"height":4}"#])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            [
                "POST /session",
                "POST /session/session-gesture/element",
                "POST /session/session-gesture/wda/element/element-gesture/doubleTap",
                "POST /session/session-gesture/wda/element/element-gesture/touchAndHold",
                "POST /session/session-gesture/wda/element/element-gesture/scroll",
                "POST /session/session-gesture/wda/element/element-gesture/dragfromtoforduration",
                "POST /session/session-gesture/wda/element/element-gesture/dragfromtoforduration",
                "GET /session/session-gesture/element/element-gesture/attribute/value",
                "GET /session/session-gesture/element/element-gesture/rect",
                "POST /session/session-gesture/wda/dragfromtoforduration",
                "POST /session/session-gesture/wda/dragfromtoforduration"
            ]
        )
        if wdaClient.requests.count >= 11 {
            XCTAssertEqual(wdaClient.requests[3].body, #"{"duration":1.25}"#)
            XCTAssertEqual(wdaClient.requests[4].body, #"{"direction":"down"}"#)
            XCTAssertEqual(wdaClient.requests[5].body, #"{"duration":0.5,"fromX":10,"fromY":20,"toX":30,"toY":40}"#)
            XCTAssertEqual(wdaClient.requests[6].body, #"{"duration":0.2,"fromX":40,"fromY":50,"toX":10,"toY":50}"#)
            XCTAssertEqual(wdaClient.requests[9].body, #"{"duration":0.2,"fromX":300,"fromY":469,"toX":100,"toY":469}"#)
            XCTAssertEqual(wdaClient.requests[10].body, #"{"duration":0.2,"fromX":100,"fromY":500,"toX":100,"toY":100}"#)
        }
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.element.doubleTap POST /session/session-gesture/wda/element/element-gesture/doubleTap started") })
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.drag POST /session/session-gesture/wda/dragfromtoforduration started") })
    }

    func testRuntimeWaitsUntilWDAElementExistsOrTimeout() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-wait-script", name: "WDA Wait", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            var button = $wda.waitUntilExists("name", "Continue", { timeout: 50, interval: 1 })
            console.log(button.id)
            var missing = $wda.waitUntilExists({ using: "id", value: "missing", timeout: 2, interval: 1 })
            console.log(missing === null)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-wait","value":{"sessionId":"session-wait"}}"#
        ]
        wdaClient.responseSequences = [
            "POST /session/session-wait/element": [
                #"{"value":null}"#,
                #"{"value":{"ELEMENT":"element-wait","element-6066-11e4-a52e-4f735466cecf":"element-wait"}}"#
            ]
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["element-wait", "true"])
        XCTAssertGreaterThanOrEqual(wdaClient.requests.count, 4)
        if wdaClient.requests.count >= 4 {
            XCTAssertEqual(wdaClient.requests[1].body, #"{"using":"name","value":"Continue"}"#)
            XCTAssertEqual(wdaClient.requests[2].body, #"{"using":"name","value":"Continue"}"#)
            XCTAssertTrue(wdaClient.requests.dropFirst(3).contains { $0.body == #"{"using":"id","value":"missing"}"# })
        }
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.waitUntilExists POST /session/session-wait/element started") })
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.range(of: #"^WDA \$wda\.waitUntilExists found in \d+ms$"#, options: .regularExpression) != nil })
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.range(of: #"^WDA \$wda\.waitUntilExists timed out in \d+ms$"#, options: .regularExpression) != nil })
    }

    func testRuntimeSupportsWaitUntilExistsNameIdAndXPathHelpers() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-wait-helper-script", name: "WDA Wait Helpers", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            console.log($wda.waitUntilExistsName("Continue", { timeout: 50, interval: 1 }).id)
            console.log($wda.waitUntilExistsId("primaryButton", { timeout: 50, interval: 1 }).id)
            console.log($wda.waitUntilExistsXPath("//XCUIElementTypeButton", { timeout: 50, interval: 1 }).id)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-wait-helper","value":{"sessionId":"session-wait-helper"}}"#
        ]
        wdaClient.responseSequences = [
            "POST /session/session-wait-helper/element": [
                #"{"value":{"ELEMENT":"element-name","element-6066-11e4-a52e-4f735466cecf":"element-name"}}"#,
                #"{"value":{"ELEMENT":"element-id","element-6066-11e4-a52e-4f735466cecf":"element-id"}}"#,
                #"{"value":{"ELEMENT":"element-xpath","element-6066-11e4-a52e-4f735466cecf":"element-xpath"}}"#
            ]
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["element-name", "element-id", "element-xpath"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            [
                "POST /session",
                "POST /session/session-wait-helper/element",
                "POST /session/session-wait-helper/element",
                "POST /session/session-wait-helper/element"
            ]
        )
        if wdaClient.requests.count >= 4 {
            XCTAssertEqual(wdaClient.requests[1].body, #"{"using":"name","value":"Continue"}"#)
            XCTAssertEqual(wdaClient.requests[2].body, #"{"using":"id","value":"primaryButton"}"#)
            XCTAssertEqual(wdaClient.requests[3].body, #"{"using":"xpath","value":"//XCUIElementTypeButton"}"#)
        }
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.waitUntilExistsName POST /session/session-wait-helper/element started") })
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.waitUntilExistsId POST /session/session-wait-helper/element started") })
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.hasPrefix("WDA $wda.waitUntilExistsXPath POST /session/session-wait-helper/element started") })
    }

    func testRuntimeAllowsWDABaseURLOverridePerFacade() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-base-url-script", name: "WDA Base URL", permissions: [.wda]),
            code: """
            console.log($wda.baseURL)
            $wda.baseURL = "http://192.168.1.10:8100"
            console.log($wda.status().value.ready)
            $wda.configure({ baseURL: "http://10.0.0.2:8100" })
            console.log($wda.status().value.ready)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "GET http://192.168.1.10:8100 /status": #"{"value":{"ready":true}}"#,
            "GET http://10.0.0.2:8100 /status": #"{"value":{"ready":true}}"#
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["http://localhost:8100", "true", "true"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.baseURL) \($0.path)" },
            ["GET http://192.168.1.10:8100 /status", "GET http://10.0.0.2:8100 /status"]
        )
    }

    func testRuntimePassesConfiguredAndPerRequestWDATimeouts() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-timeouts-script", name: "WDA Timeouts", permissions: [.wda]),
            code: """
            $wda.configure({ requestTimeout: 3000 })
            $wda.start({ bundleId: "com.example.Target" })
            $wda.findName("Slow Missing")
            $wda.findName("Fast Missing", { timeout: 1200 })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "POST /session": #"{"sessionId":"session-timeout","value":{"sessionId":"session-timeout"}}"#
        ]

        _ = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertEqual(wdaClient.requests.map(\.timeout), [3.0, 3.0, 1.2])
    }

    func testRuntimeProbesWDAServerUntilStatusReady() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-probe-script", name: "WDA Probe", permissions: [.wda]),
            code: """
            var result = $wda.probe({ timeout: 50, interval: 1 })
            console.log(result.ready)
            console.log(result.response.value.ready)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responseSequences = [
            "GET /status": [
                "",
                #"{"value":{"ready":false}}"#,
                #"{"value":{"ready":true}}"#
            ]
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["true", "true"])
        XCTAssertEqual(
            wdaClient.requests.map { "\($0.method) \($0.path)" },
            ["GET /status", "GET /status", "GET /status"]
        )
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.range(of: #"^WDA \$wda\.probe ready in \d+ms$"#, options: .regularExpression) != nil })
    }

    func testRuntimeProbeReturnsFalseWhenWDAServerDoesNotBecomeReady() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-probe-timeout-script", name: "WDA Probe Timeout", permissions: [.wda]),
            code: """
            var result = $wda.probe({ timeout: 2, interval: 1 })
            console.log(result.ready)
            console.log(result.response === null)
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)
        wdaClient.responses = [
            "GET /status": ""
        ]

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(result.logs.filter { $0.level == .info }.map(\.message), ["false", "true"])
        XCTAssertTrue(result.logs.contains { $0.level == .network && $0.message.range(of: #"^WDA \$wda\.probe timed out in \d+ms$"#, options: .regularExpression) != nil })
    }

    func testRuntimeWaitsForEachWDARequestBeforeRunningNextCommand() {
        let runtime = ScriptRuntime()
        let permissionManager = PermissionManager(store: InMemoryPermissionStore())
        let wdaClient = OrderedWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "wda-sync-script", name: "WDA Sync", permissions: [.wda]),
            code: """
            $wda.start({ bundleId: "com.example.Target" })
            $wda.open()
            $wda.tap({ x: 10, y: 20 })
            """
        )
        permissionManager.setDecision(.allowed, scriptId: script.id, permission: .wda)

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: permissionManager,
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(
            wdaClient.events,
            [
                "start /session",
                "finish /session",
                "start /session/session-sync/wda/apps/activate",
                "finish /session/session-sync/wda/apps/activate",
                "start /session/session-sync/wda/tap",
                "finish /session/session-sync/wda/tap"
            ]
        )
    }

    func testRuntimeDeniesWDABridgeWithoutPermissionDecision() {
        let runtime = ScriptRuntime()
        let wdaClient = RecordingWDAClient()
        let script = Script(
            manifest: ScriptManifest(id: "denied-wda", name: "Denied WDA", permissions: [.wda]),
            code: #"console.log($wda.request("GET", "/status", null, { session: false }) === null)"#
        )

        let result = runtime.run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: InMemoryPermissionStore()),
                storage: ToolaStorage(rootURL: rootURL),
                clipboard: InMemoryClipboard(),
                httpClient: StubHTTPClient(),
                wdaClient: wdaClient
            )
        )

        XCTAssertTrue(result.success)
        XCTAssertEqual(wdaClient.requests.count, 0)
        XCTAssertTrue(result.logs.contains { $0.level == .permission && $0.message == "Permission denied: wda" })
        XCTAssertTrue(result.logs.contains { $0.level == .info && $0.message == "true" })
    }

    func testValidateSyntaxReturnsNilForValidJavaScript() {
        let runtime = ScriptRuntime()

        let diagnostic = runtime.validateSyntax("const value = 1 + 2\nconsole.log(value)")

        XCTAssertNil(diagnostic)
    }

    func testValidateSyntaxReturnsDiagnosticForInvalidJavaScript() {
        let runtime = ScriptRuntime()

        let diagnostic = runtime.validateSyntax("const value =")

        XCTAssertNotNil(diagnostic)
        XCTAssertEqual(diagnostic?.severity, .error)
        XCTAssertFalse(diagnostic?.message.isEmpty ?? true)
    }

    func testValidateSyntaxDoesNotExecuteScriptSideEffects() {
        let runtime = ScriptRuntime()

        let diagnostic = runtime.validateSyntax("""
        var sideEffect = $http.get("https://example.com")
        if (sideEffect) {
          console.log(sideEffect)
        }
        """)

        XCTAssertNil(diagnostic)
    }
}

private func makePNGBase64(width: Int, height: Int) throws -> String {
#if canImport(CoreGraphics) && canImport(ImageIO) && canImport(UniformTypeIdentifiers)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw XCTSkip("Could not create PNG context")
    }

    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = context.makeImage() else {
        throw XCTSkip("Could not create PNG image")
    }

    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw XCTSkip("Could not create PNG destination")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw XCTSkip("Could not finalize PNG")
    }
    return data.base64EncodedString()
#else
    throw XCTSkip("PNG generation is unsupported on this platform")
#endif
}

private func pngSize(base64: String) throws -> CGSize {
#if canImport(CoreGraphics) && canImport(ImageIO)
    let parts = base64.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
    let payload = parts.count == 2 ? String(parts[1]) : base64
    let data = try XCTUnwrap(Data(base64Encoded: payload))
    let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    return CGSize(width: image.width, height: image.height)
#else
    throw XCTSkip("PNG decoding is unsupported on this platform")
#endif
}

private func XCTAssertMatches(
    _ value: String,
    _ pattern: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertNotNil(
        value.range(of: pattern, options: .regularExpression),
        "\(value) did not match \(pattern)",
        file: file,
        line: line
    )
}

private final class RecordingWDAClient: ToolaWDAClient {
    struct Request: Equatable {
        var method: String
        var baseURL: String
        var path: String
        var body: String?
        var timeout: Double?
    }

    var responses: [String: String] = [:]
    var responseSequences: [String: [String]] = [:]
    private(set) var requests: [Request] = []

    func request(method: String, baseURL: String, path: String, body: String?, timeout: Double?) throws -> String {
        requests.append(Request(method: method, baseURL: baseURL, path: path, body: body, timeout: timeout))
        let fullKey = "\(method) \(baseURL) \(path)"
        let pathKey = "\(method) \(path)"
        if var sequence = responseSequences[fullKey], !sequence.isEmpty {
            let response = sequence.removeFirst()
            responseSequences[fullKey] = sequence
            return response
        }
        if var sequence = responseSequences[pathKey], !sequence.isEmpty {
            let response = sequence.removeFirst()
            responseSequences[pathKey] = sequence
            return response
        }
        return responses[fullKey] ?? responses[pathKey] ?? #"{"value":null}"#
    }
}

private final class OrderedWDAClient: ToolaWDAClient {
    private(set) var events: [String] = []

    func request(method: String, baseURL: String, path: String, body: String?, timeout: Double?) throws -> String {
        events.append("start \(path)")
        if path.contains("/wda/apps/activate") {
            Thread.sleep(forTimeInterval: 0.03)
        }
        events.append("finish \(path)")

        if path == "/session" {
            return #"{"sessionId":"session-sync","value":{"sessionId":"session-sync"}}"#
        }
        return #"{"value":null}"#
    }
}
