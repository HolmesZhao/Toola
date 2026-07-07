import XCTest
@testable import ToolaCore

final class ScriptStoreTests: XCTestCase {
    private var rootURL: URL!
    private var store: ScriptStore!

    override func setUpWithError() throws {
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolaTests-\(UUID().uuidString)", isDirectory: true)
        store = ScriptStore(rootURL: rootURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootURL)
    }

    func testCreateSaveLoadAndSearchScript() throws {
        var script = try store.createScript(
            name: "Clean Clipboard",
            template: "console.log('hello')",
            permissions: [.clipboard, .ui],
            folderPath: "Demo"
        )

        script.code = "console.log('updated')"
        script.manifest.tags = ["text", "clipboard"]
        try store.saveScript(script)

        let loaded = try store.loadScripts()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].manifest.name, "Clean Clipboard")
        XCTAssertEqual(loaded[0].code, "console.log('updated')")
        XCTAssertEqual(loaded[0].manifest.permissions, [.clipboard, .ui])
        XCTAssertEqual(loaded[0].manifest.folderPath, "Demo")

        let matches = try store.searchScripts(query: "clip")
        XCTAssertEqual(matches.map(\.id), [script.id])
    }

    func testDuplicateAndDeleteScript() throws {
        let original = try store.createScript(name: "API Tool", template: "$http.get('https://example.com')")
        let duplicate = try store.duplicateScript(id: original.id)

        XCTAssertNotEqual(original.id, duplicate.id)
        XCTAssertEqual(duplicate.manifest.name, "API Tool Copy")
        XCTAssertEqual(try store.loadScripts().count, 2)

        try store.deleteScript(id: original.id)

        let remaining = try store.loadScripts()
        XCTAssertEqual(remaining.map(\.id), [duplicate.id])
    }

    func testSeedTemplatesRestoresBuiltInDemosAndPreservesUserScripts() throws {
        let seeded = try store.seedTemplatesIfNeeded()
        XCTAssertGreaterThanOrEqual(seeded.count, 3)
        XCTAssertEqual(Set(seeded.map(\.manifest.folderPath)), ["Demo"])
        XCTAssertEqual(Set(try store.loadScripts().map(\.manifest.folderPath)), ["Demo"])
        XCTAssertEqual(try store.loadScripts().count, seeded.count)

        let wdaDemo = try XCTUnwrap(try store.loadScripts().first { $0.id == ScriptTemplates.wdaDemo.id })
        var editedDemo = wdaDemo
        editedDemo.manifest.name = "Edited WDA"
        editedDemo.manifest.permissions = []
        editedDemo.manifest.tags = ["edited"]
        editedDemo.code = "console.log('edited once')"
        try store.saveScript(editedDemo)
        let userScript = try store.createScript(name: "Mine", template: "console.log('mine')")

        let secondSeed = try store.seedTemplatesIfNeeded()
        let scripts = try store.loadScripts()
        let restoredDemo = try XCTUnwrap(scripts.first { $0.id == ScriptTemplates.wdaDemo.id })
        XCTAssertEqual(secondSeed.count, ScriptTemplates.all.count)
        XCTAssertEqual(scripts.count, seeded.count + 1)
        XCTAssertEqual(restoredDemo.manifest.name, ScriptTemplates.wdaDemo.name)
        XCTAssertEqual(restoredDemo.manifest.permissions, ScriptTemplates.wdaDemo.permissions)
        XCTAssertEqual(restoredDemo.manifest.tags, ScriptTemplates.wdaDemo.tags)
        XCTAssertEqual(restoredDemo.code, ScriptTemplates.wdaDemo.code)
        XCTAssertTrue(scripts.contains { $0.id == userScript.id })
    }

    func testConcurrentSeedAndLoadDoesNotExposePartialTemplateWrites() throws {
        let userScript = try store.createScript(name: "Shortcut Target", template: #"$result = "ok""#)
        let store = try XCTUnwrap(store)
        let userScriptId = userScript.id
        let queue = DispatchQueue(label: "toola.script-store.concurrent-test", attributes: .concurrent)
        let group = DispatchGroup()
        let state = ConcurrentScriptStoreTestState()

        for _ in 0..<20 {
            group.enter()
            queue.async {
                defer { group.leave() }
                do {
                    _ = try store.seedTemplatesIfNeeded()
                } catch {
                    state.append(error)
                }
            }
        }

        for _ in 0..<20 {
            group.enter()
            queue.async {
                defer { group.leave() }
                do {
                    let scripts = try store.loadScripts()
                    if scripts.contains(where: { $0.id == userScriptId }) {
                        state.incrementUserScriptLoadCount()
                    }
                } catch {
                    state.append(error)
                }
            }
        }

        group.wait()

        let errors = state.errors
        XCTAssertTrue(errors.isEmpty, "Concurrent script store operations failed: \(errors)")
        XCTAssertEqual(state.userScriptLoadCount, 20)
    }

    func testDefaultDemoScriptsCannotBeDeletedButUserScriptsCan() throws {
        try store.seedTemplatesIfNeeded()
        let demo = try XCTUnwrap(try store.loadScripts().first { $0.id == ScriptTemplates.wdaDemo.id })
        let userScript = try store.createScript(name: "Scratch", template: "console.log('scratch')")

        try store.deleteScript(id: demo.id)
        try store.deleteScript(id: userScript.id)

        let scripts = try store.loadScripts()
        XCTAssertTrue(scripts.contains { $0.id == demo.id })
        XCTAssertFalse(scripts.contains { $0.id == userScript.id })
    }

    func testFoundationDemoTemplatesCoverSupportedAPIs() {
        assertTemplate(ScriptTemplates.deviceDemo, contains: [
            "$device.info", "$device.ssid", "$device.networkType", "$device.space", "$device.taptic",
            "$device.wlanAddress", "$device.isDarkMode", "$device.isIphoneX", "$device.isIphonePlus",
            "$device.isIpad", "$device.isIpadPro", "$device.hasTouchID", "$device.hasFaceID", "$device.isVoiceOverOn"
        ])
        assertTemplate(ScriptTemplates.appDemo, contains: [
            "$app.theme", "$app.minSDKVer", "$app.minOSVer", "$app.tips", "$app.info", "$app.idleTimerDisabled",
            "$app.close", "$app.isDebugging", "$app.env", "$env", "$app.widgetIndex", "$app.rotateDisabled",
            "$app.openURL", "$app.openBrowser", "$app.preview", "$app.runScript", "$app.listen", "$app.notify"
        ])
        assertTemplate(ScriptTemplates.systemExportDemo, contains: [
            "$system.brightness", "$system.volume", "$system.call", "$system.sms", "$system.mailto",
            "$system.facetime", "$system.exportToFiles"
        ])
        assertTemplate(ScriptTemplates.networkDemo, contains: [
            "$http.get", "$http.post", "$http.download", "$network.proxy_settings"
        ])
        assertTemplate(ScriptTemplates.wdaDemo, contains: [
            "$wda.baseURL", "$wda.configure", "$wda.start", "$wda.open({ sleep: 500 })", "$wda.tap",
            "$wda.snapshot", "excludedAttributes", "$wda.waitUntilExists", "$wda.input", "$wda.close", "$wda.stop"
        ])
        XCTAssertEqual(ScriptTemplates.wdaDemo.permissions, [.wda])
        assertTemplate(ScriptTemplates.cacheDemo, contains: [
            "$cache.set", "$cache.setAsync", "$cache.get", "$cache.getAsync",
            "$cache.remove", "$cache.removeAsync", "$cache.clear", "$cache.clearAsync"
        ])
        assertTemplate(ScriptTemplates.keychainDemo, contains: [
            "$keychain.set", "$keychain.get", "$keychain.keys", "$keychain.remove", "$keychain.clear"
        ])
        assertTemplate(ScriptTemplates.threadDemo, contains: [
            "$thread.main", "$thread.background", "$delay", "$wait", "$timer.schedule", "cancel()", "invalidate()"
        ])
        assertTemplate(ScriptTemplates.clipboardDemo, contains: [
            "$clipboard.text", "$clipboard.image", "$clipboard.items", "$clipboard.phoneNumbers", "$clipboard.phoneNumber",
            "$clipboard.links", "$clipboard.link", "$clipboard.emails", "$clipboard.email", "$clipboard.dates",
            "$clipboard.date", "$clipboard.setTextLocalOnly", "$clipboard.set", "$clipboard.copy", "$clipboard.clear"
        ])
    }

    private func assertTemplate(_ template: ScriptTemplate, contains fragments: [String], file: StaticString = #filePath, line: UInt = #line) {
        for fragment in fragments {
            XCTAssertTrue(
                template.code.contains(fragment),
                "\(template.name) should demonstrate \(fragment)",
                file: file,
                line: line
            )
        }
    }
}

private final class ConcurrentScriptStoreTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var storedErrors: [Error] = []
    private var storedUserScriptLoadCount = 0

    var errors: [Error] {
        lock.lock()
        defer { lock.unlock() }
        return storedErrors
    }

    var userScriptLoadCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedUserScriptLoadCount
    }

    func append(_ error: Error) {
        lock.lock()
        storedErrors.append(error)
        lock.unlock()
    }

    func incrementUserScriptLoadCount() {
        lock.lock()
        storedUserScriptLoadCount += 1
        lock.unlock()
    }
}
