import XCTest
@testable import Toola

@MainActor
final class AppModelTests: XCTestCase {
    nonisolated(unsafe) private var rootURL: URL!

    override func setUpWithError() throws {
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolaAppModelTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootURL)
    }

    func testRunScriptReturnsBeforeSlowHTTPFinishes() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard(),
            httpClientFactory: { SlowHTTPClient() }
        )
        let script = Script(
            manifest: ScriptManifest(id: "slow-script", name: "Slow", permissions: [.network]),
            code: #"console.log($http.get("https://example.com/slow"))"#
        )
        model.setPermission(.allowed, script: script, permission: .network)

        let startedAt = Date()
        model.runScript(script)

        XCTAssertLessThan(Date().timeIntervalSince(startedAt), 0.2)
        XCTAssertTrue(model.isRunning(script))

        try await Task.sleep(for: .seconds(2))

        XCTAssertFalse(model.isRunning(script))
        XCTAssertEqual(model.latestResult?.scriptId, script.id)
        XCTAssertEqual(model.latestResult?.logs.last?.message, "slow response")
    }

    func testPermissionDecisionShowsToast() {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        let script = Script(
            manifest: ScriptManifest(id: "permission-script", name: "Permission", permissions: [.network]),
            code: ""
        )

        model.setPermission(.allowed, script: script, permission: .network)
        XCTAssertEqual(model.toastMessage, "Network allowed")

        model.setPermission(.denied, script: script, permission: .network)
        XCTAssertEqual(model.toastMessage, "Network denied")
    }

    func testRunScriptPreviewsBase64ImageThroughAppBridge() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        let imageBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII="
        let script = Script(
            manifest: ScriptManifest(id: "preview-script", name: "Preview", permissions: [.ui]),
            code: #"console.log($app.preview("data:image/png;base64,\#(imageBase64)"))"#
        )
        model.setPermission(.allowed, script: script, permission: .ui)

        model.runScript(script)

        for _ in 0..<30 {
            if model.latestResult?.scriptId == script.id, model.previewImage != nil {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        XCTAssertEqual(model.latestResult?.scriptId, script.id)
        XCTAssertEqual(model.latestResult?.logs.map(\.message), ["true"])
        XCTAssertEqual(model.previewImage?.data, Data(base64Encoded: imageBase64))
    }

    func testRunScriptInlinesAnotherScriptByName() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()

        var target = try XCTUnwrap(model.createScript(name: "Target Script"))
        target.code = """
        console.log("target one")
        console.log("target two")
        """
        model.saveScript(target)

        var caller = try XCTUnwrap(model.createScript(name: "Caller Script"))
        caller.code = """
        console.log("start test")
        $app.runScript("Target Script")
        console.log("end test")
        """
        model.saveScript(caller)

        model.runScript(caller)

        for _ in 0..<30 {
            if model.latestResult?.scriptId == caller.id {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        XCTAssertEqual(model.latestResult?.scriptId, caller.id)
        XCTAssertEqual(model.latestResult?.logs.map(\.message), ["start test", "target one", "target two", "end test"])
    }

    func testRunScriptInlinesAnotherScriptByIdInCurrentContext() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()

        var target = try XCTUnwrap(model.createScript(name: "Runnable By Id"))
        target.code = """
        var includedValue = "id target value"
        console.log("id target ran")
        """
        model.saveScript(target)

        var caller = try XCTUnwrap(model.createScript(name: "Caller By Id"))
        caller.code = """
        console.log("caller start")
        console.log($app.runScript("\(target.id)"))
        console.log(includedValue)
        console.log("caller end")
        """
        model.saveScript(caller)

        model.runScript(caller)

        for _ in 0..<30 {
            if model.latestResult?.scriptId == caller.id {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        XCTAssertEqual(model.latestResult?.scriptId, caller.id)
        XCTAssertEqual(model.latestResult?.logs.map(\.message), ["caller start", "id target ran", "true", "id target value", "caller end"])
    }

    func testCreateAndDeleteDirectoryDeletesContainedScripts() throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()

        let folder = model.createDirectory(name: "Work")
        XCTAssertEqual(folder?.name, "Work")
        XCTAssertTrue(model.rootFolders.contains { $0.path == "Work" && $0.count == 0 })

        let first = model.createScript(folderPath: "Work")
        let second = model.createScript(folderPath: "Work")
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertEqual(model.scripts(in: "Work").count, 2)

        model.deleteDirectory(path: "Work")

        XCTAssertFalse(model.rootFolders.contains { $0.path == "Work" })
        XCTAssertTrue(model.scripts(in: "Work").isEmpty)
        XCTAssertFalse(model.scripts.contains { $0.id == first?.id || $0.id == second?.id })
    }

    func testNamedCreateAndRenameScriptAndDirectory() throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()

        let folder = try XCTUnwrap(model.createDirectory(name: "  Projects  "))
        XCTAssertEqual(folder.name, "Projects")

        let script = try XCTUnwrap(model.createScript(name: "Formatter", folderPath: "Projects"))
        XCTAssertEqual(script.manifest.name, "Formatter")
        XCTAssertEqual(script.manifest.folderPath, "Projects")

        model.renameScript(script, name: "Clipboard Formatter")
        XCTAssertTrue(model.scripts(in: "Projects").contains { $0.id == script.id && $0.manifest.name == "Clipboard Formatter" })

        model.renameDirectory(path: "Projects", name: "Utilities")
        XCTAssertFalse(model.rootFolders.contains { $0.path == "Projects" })
        XCTAssertTrue(model.rootFolders.contains { $0.path == "Utilities" })
        XCTAssertTrue(model.scripts(in: "Utilities").contains { $0.id == script.id && $0.manifest.name == "Clipboard Formatter" })
        XCTAssertTrue(model.scripts(in: "Projects").isEmpty)
    }

    func testDuplicateNamesAreRejectedWithinTheSameScope() throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()

        XCTAssertNotNil(model.createDirectory(name: "Work"))
        XCTAssertNil(model.createDirectory(name: " Work "))
        XCTAssertEqual(model.lastErrorMessage, "A directory named Work already exists.")

        let first = try XCTUnwrap(model.createScript(name: "Parser", folderPath: "Work"))
        XCTAssertNil(model.createScript(name: "Parser", folderPath: "Work"))
        XCTAssertEqual(model.lastErrorMessage, "A script named Parser already exists in Work.")

        let rootScript = try XCTUnwrap(model.createScript(name: "Parser"))
        XCTAssertNotEqual(first.manifest.folderPath, rootScript.manifest.folderPath)

        let second = try XCTUnwrap(model.createScript(name: "Cleaner", folderPath: "Work"))
        model.renameScript(second, name: "Parser")
        XCTAssertEqual(model.scripts(in: "Work").first { $0.id == second.id }?.manifest.name, "Cleaner")
        XCTAssertEqual(model.lastErrorMessage, "A script named Parser already exists in Work.")
    }

    func testWebDAVMirrorExportsAndImportsEditableScriptTree() throws {
        let store = ScriptStore(rootURL: rootURL)
        try store.createDirectory(path: "Work")
        let script = try store.createScript(
            name: "Parser",
            template: #"console.log("original")"#,
            folderPath: "Work"
        )
        let mirror = WebDAVScriptMirror(rootURL: rootURL.appendingPathComponent("webdav", isDirectory: true))

        try mirror.refresh(scripts: store.loadScripts(), directories: store.loadDirectories())

        let mainURL = mirror.rootURL
            .appendingPathComponent("Work", isDirectory: true)
            .appendingPathComponent("Parser", isDirectory: true)
            .appendingPathComponent("main.js", isDirectory: false)
        XCTAssertEqual(try String(contentsOf: mainURL, encoding: .utf8), #"console.log("original")"#)

        let updated = #"console.log("edited through webdav")"#
        try updated.write(to: mainURL, atomically: true, encoding: .utf8)
        try mirror.syncToStore(store)

        XCTAssertEqual(try store.loadScripts().first { $0.id == script.id }?.code, updated)
    }

    func testWebDAVMirrorImportsCreatedAndDeletedScriptFiles() throws {
        let store = ScriptStore(rootURL: rootURL)
        let script = try store.createScript(name: "Scratch", template: "console.log(1)")
        let mirror = WebDAVScriptMirror(rootURL: rootURL.appendingPathComponent("webdav", isDirectory: true))
        try mirror.refresh(scripts: store.loadScripts(), directories: store.loadDirectories())

        let scratchURL = mirror.rootURL
            .appendingPathComponent("Scratch", isDirectory: true)
            .appendingPathComponent("main.js", isDirectory: false)
        try FileManager.default.removeItem(at: scratchURL)

        let createdURL = mirror.rootURL
            .appendingPathComponent("Work", isDirectory: true)
            .appendingPathComponent("Created", isDirectory: true)
            .appendingPathComponent("main.js", isDirectory: false)
        try FileManager.default.createDirectory(at: createdURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"console.log("created")"#.write(to: createdURL, atomically: true, encoding: .utf8)

        try mirror.syncToStore(store)

        let scripts = try store.loadScripts()
        XCTAssertFalse(scripts.contains { $0.id == script.id })
        XCTAssertEqual(scripts.first { $0.manifest.name == "Created" && $0.manifest.folderPath == "Work" }?.code, #"console.log("created")"#)
    }

    func testWebDAVServerServesAndUpdatesScriptTreeOverHTTP() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()
        XCTAssertNotNil(model.createDirectory(name: "Work"))
        XCTAssertNotNil(model.createScript(name: "Parser", folderPath: "Work"))

        model.startWebServer()
        defer { model.stopWebServer() }

        var address: String?
        for _ in 0..<20 {
            if let serverAddress = model.webServerAddress {
                address = serverAddress
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        let serverAddress = try XCTUnwrap(address)
        let root = try XCTUnwrap(URL(string: serverAddress + "/"))
        var propfind = URLRequest(url: root)
        propfind.httpMethod = "PROPFIND"
        propfind.setValue("1", forHTTPHeaderField: "Depth")
        let (_, treeResponse) = try await URLSession.shared.data(for: propfind)
        XCTAssertEqual((treeResponse as? HTTPURLResponse)?.statusCode, 207)

        let fileURL = try XCTUnwrap(URL(string: "Work/Parser/main.js", relativeTo: root))
        let (initialData, getResponse) = try await URLSession.shared.data(from: fileURL)
        XCTAssertEqual((getResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue((String(data: initialData, encoding: .utf8) ?? "").contains("Hello Toola"))

        let updated = #"console.log("saved through gcd webdav")"#
        var put = URLRequest(url: fileURL)
        put.httpMethod = "PUT"
        put.httpBody = Data(updated.utf8)
        let (_, putResponse) = try await URLSession.shared.data(for: put)
        XCTAssertTrue([200, 201, 204].contains((putResponse as? HTTPURLResponse)?.statusCode ?? 0))

        for _ in 0..<20 {
            if model.scripts(in: "Work").first(where: { $0.manifest.name == "Parser" })?.code == updated {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.scripts(in: "Work").first { $0.manifest.name == "Parser" }?.code, updated)
    }

    func testWebDAVServerServesBrowsableDirectoryListingsOverHTTP() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()
        XCTAssertNotNil(model.createDirectory(name: "Work"))
        XCTAssertNotNil(model.createScript(name: "Parser", folderPath: "Work"))

        model.startWebServer()
        defer { model.stopWebServer() }

        let root = try await webServerRoot(for: model)
        let (rootData, rootResponse) = try await URLSession.shared.data(from: root)
        XCTAssertEqual((rootResponse as? HTTPURLResponse)?.statusCode, 200)
        let rootHTML = String(data: rootData, encoding: .utf8) ?? ""
        XCTAssertTrue(rootHTML.contains("Work/"), rootHTML)

        let workURL = try XCTUnwrap(URL(string: "Work/", relativeTo: root))
        let (workData, workResponse) = try await URLSession.shared.data(from: workURL)
        XCTAssertEqual((workResponse as? HTTPURLResponse)?.statusCode, 200)
        let workHTML = String(data: workData, encoding: .utf8) ?? ""
        XCTAssertTrue(workHTML.contains("Parser/"), workHTML)

        let scriptURL = try XCTUnwrap(URL(string: "Work/Parser/main.js", relativeTo: root))
        let (scriptData, scriptResponse) = try await URLSession.shared.data(from: scriptURL)
        XCTAssertEqual((scriptResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue((String(data: scriptData, encoding: .utf8) ?? "").contains("Hello Toola"))
    }

    func testWebDAVServerAcceptsDepthZeroDeleteForScriptFiles() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()
        XCTAssertNotNil(model.createDirectory(name: "WDA"))
        XCTAssertNotNil(model.createScript(name: "Other", folderPath: "WDA"))

        model.startWebServer()
        defer { model.stopWebServer() }

        let root = try await webServerRoot(for: model)
        let fileURL = try XCTUnwrap(URL(string: "WDA/Other/main.js", relativeTo: root))
        var delete = URLRequest(url: fileURL)
        delete.httpMethod = "DELETE"
        delete.setValue("0", forHTTPHeaderField: "Depth")

        let (deleteData, response) = try await URLSession.shared.data(for: delete)
        let deleteStatus = (response as? HTTPURLResponse)?.statusCode
        XCTAssertEqual(
            deleteStatus,
            204,
            "DELETE status \(deleteStatus.map(String.init) ?? "nil"): \(String(data: deleteData, encoding: .utf8) ?? "")"
        )

        for _ in 0..<20 {
            if model.scripts(in: "WDA").isEmpty {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(model.scripts(in: "WDA").isEmpty)
    }

    func testWebDAVServerTreatsRangedPUTAsFullScriptSave() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()
        XCTAssertNotNil(model.createDirectory(name: "WDA"))
        XCTAssertNotNil(model.createScript(name: "Other", folderPath: "WDA"))

        model.startWebServer()
        defer { model.stopWebServer() }

        let root = try await webServerRoot(for: model)
        let fileURL = try XCTUnwrap(URL(string: "WDA/Other/main.js", relativeTo: root))
        let updated = #"console.log("saved with range header")"#
        var put = URLRequest(url: fileURL)
        put.httpMethod = "PUT"
        put.httpBody = Data(updated.utf8)
        put.setValue("bytes=0-\(updated.utf8.count - 1)", forHTTPHeaderField: "Range")

        let (putData, response) = try await URLSession.shared.data(for: put)
        let status = (response as? HTTPURLResponse)?.statusCode
        XCTAssertTrue(
            [200, 201, 204].contains(status ?? 0),
            "PUT status \(status.map(String.init) ?? "nil"): \(String(data: putData, encoding: .utf8) ?? "")"
        )

        for _ in 0..<20 {
            if model.scripts(in: "WDA").first(where: { $0.manifest.name == "Other" })?.code == updated {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.scripts(in: "WDA").first { $0.manifest.name == "Other" }?.code, updated)
    }

    func testWebDAVServerAcceptsWebDAVSchemeMoveDestination() async throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        model.bootstrap()
        XCTAssertNotNil(model.createDirectory(name: "WDA"))
        XCTAssertNotNil(model.createScript(name: "Other", folderPath: "WDA"))

        model.startWebServer()
        defer { model.stopWebServer() }

        let root = try await webServerRoot(for: model)
        let tempURL = try XCTUnwrap(URL(string: "WDA/Other/main.tmp.js", relativeTo: root))
        let destinationURL = try XCTUnwrap(URL(string: "WDA/Other/main.js", relativeTo: root))
        let updated = #"console.log("saved through webdav scheme move")"#

        var put = URLRequest(url: tempURL)
        put.httpMethod = "PUT"
        put.httpBody = Data(updated.utf8)
        let (putData, putResponse) = try await URLSession.shared.data(for: put)
        let putStatus = (putResponse as? HTTPURLResponse)?.statusCode
        XCTAssertTrue(
            [200, 201, 204].contains(putStatus ?? 0),
            "PUT status \(putStatus.map(String.init) ?? "nil"): \(String(data: putData, encoding: .utf8) ?? "")"
        )

        var tempGet = URLRequest(url: tempURL)
        tempGet.cachePolicy = .reloadIgnoringLocalCacheData
        let (tempData, tempResponse) = try await URLSession.shared.data(for: tempGet)
        XCTAssertEqual((tempResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(String(data: tempData, encoding: .utf8), updated)

        var move = URLRequest(url: tempURL)
        move.httpMethod = "MOVE"
        move.setValue("T", forHTTPHeaderField: "Overwrite")
        move.setValue(destinationURL.absoluteString.replacingOccurrences(of: "http://", with: "webdav://"), forHTTPHeaderField: "Destination")
        let (moveData, moveResponse) = try await URLSession.shared.data(for: move)
        let moveStatus = (moveResponse as? HTTPURLResponse)?.statusCode
        XCTAssertTrue(
            [200, 201, 204].contains(moveStatus ?? 0),
            "MOVE status \(moveStatus.map(String.init) ?? "nil"): \(String(data: moveData, encoding: .utf8) ?? "")"
        )

        var movedGet = URLRequest(url: destinationURL)
        movedGet.cachePolicy = .reloadIgnoringLocalCacheData
        let (movedData, movedResponse) = try await URLSession.shared.data(for: movedGet)
        XCTAssertEqual((movedResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(String(data: movedData, encoding: .utf8), updated)

        for _ in 0..<20 {
            if model.scripts(in: "WDA").first(where: { $0.manifest.name == "Other" })?.code == updated {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.scripts(in: "WDA").first { $0.manifest.name == "Other" }?.code, updated)
    }

    private func webServerRoot(for model: AppModel) async throws -> URL {
        var address: String?
        for _ in 0..<20 {
            if let serverAddress = model.webServerAddress {
                address = serverAddress
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        let serverAddress = try XCTUnwrap(address)
        let advertisedURL = try XCTUnwrap(URL(string: serverAddress + "/"))
        let port = try XCTUnwrap(advertisedURL.port)
        return try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/"))
    }

    func testBundledDocumentationIncludesDemoLogsAndEditorConnectionGuide() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let guideURL = repoRoot
            .appendingPathComponent("Toola", isDirectory: true)
            .appendingPathComponent("ToolaJavaScriptGuide.html")
        let html = try String(contentsOf: guideURL, encoding: .utf8)

        for demoName in [
            "Clean Clipboard",
            "API Probe",
            "Storage Note",
            "Device Demo",
            "App Demo",
            "System Export Demo",
            "Network Demo",
            "Cache Demo",
            "Keychain Demo",
            "Thread Demo",
            "Clipboard Demo"
        ] {
            XCTAssertTrue(html.contains(demoName), "Missing demo documentation: \(demoName)")
        }

        for expectedLog in [
            "Cleaned clipboard text",
            "Info: ",
            "Theme: ",
            "Exported: true",
            "Downloaded: 8",
            "setAsync: true",
            "demo-secret",
            "background",
            "copied clipboard text"
        ] {
            XCTAssertTrue(html.contains(expectedLog), "Missing expected log documentation: \(expectedLog)")
        }

        XCTAssertTrue(html.contains("VSCode"))
        XCTAssertTrue(html.contains("Antigravity"))
        XCTAssertTrue(html.contains("PROPFIND /"))
        XCTAssertTrue(html.contains("PUT /Work/Parser/main.js"))
    }

    func testDocumentationWebViewAllowsLocalGuideJavaScript() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let documentationViewURL = repoRoot
            .appendingPathComponent("Toola", isDirectory: true)
            .appendingPathComponent("Views", isDirectory: true)
            .appendingPathComponent("DocumentationView.swift")
        let source = try String(contentsOf: documentationViewURL, encoding: .utf8)

        XCTAssertTrue(source.contains("allowsContentJavaScript = true"))
        XCTAssertFalse(source.contains("allowsContentJavaScript = false"))
    }

    func testExportDocumentationMarkdownWritesShareableMarkdownFile() throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        let html = """
        <html><body>
        <h1>Toola JavaScript Guide</h1>
        <p>Use <code>console.log</code> for output.</p>
        <pre><code>console.log("Hello Toola")</code></pre>
        </body></html>
        """

        model.exportDocumentationMarkdown(html: html)

        let exportURL = try XCTUnwrap(model.exportFile?.url)
        XCTAssertEqual(exportURL.pathExtension, "md")
        XCTAssertEqual(exportURL.lastPathComponent, "Toola-JavaScript-Guide.md")
        let markdown = try String(contentsOf: exportURL, encoding: .utf8)
        XCTAssertTrue(markdown.contains("# Toola JavaScript Guide"))
        XCTAssertTrue(markdown.contains("Use `console.log` for output."))
        XCTAssertTrue(markdown.contains("```js\nconsole.log(\"Hello Toola\")\n```"))
    }

    func testAppDeviceInfoProviderReturnsNonZeroSnapshot() throws {
        let provider = AppDeviceInfoProvider()

        let info = try XCTUnwrap(jsonObject(provider.infoJSON))
        let screen = try XCTUnwrap(info["screen"] as? [String: Any])
        let battery = try XCTUnwrap(info["battery"] as? [String: Any])
        XCTAssertGreaterThan(screen["width"] as? Double ?? 0, 0)
        XCTAssertGreaterThan(screen["height"] as? Double ?? 0, 0)
        XCTAssertGreaterThan(screen["scale"] as? Double ?? 0, 0)
        XCTAssertGreaterThanOrEqual(battery["level"] as? Double ?? -1, 0)

        let space = try XCTUnwrap(jsonObject(provider.spaceJSON))
        let disk = try XCTUnwrap(space["disk"] as? [String: Any])
        let diskFree = try XCTUnwrap(disk["free"] as? [String: Any])
        let diskTotal = try XCTUnwrap(disk["total"] as? [String: Any])
        XCTAssertGreaterThan(diskFree["bytes"] as? Int64 ?? 0, 0)
        XCTAssertGreaterThan(diskTotal["bytes"] as? Int64 ?? 0, 0)

        let memory = try XCTUnwrap(space["memory"] as? [String: Any])
        let memoryTotal = try XCTUnwrap(memory["total"] as? [String: Any])
        XCTAssertGreaterThan(memoryTotal["bytes"] as? UInt64 ?? 0, 0)
    }

    func testShortcutRunnerRunsSelectedScriptWithInput() throws {
        let store = ScriptStore(rootURL: rootURL)
        let script = try store.createScript(
            name: "Shortcut Echo",
            template: #"console.log("shortcut: " + $shortcut.input)"#
        )

        let summary = try ToolaShortcutRunner.run(
            scriptId: script.id,
            input: "from shortcut",
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard(),
            httpClient: StubHTTPClient()
        )

        XCTAssertTrue(summary.contains("shortcut: from shortcut"))
    }

    func testShortcutRunnerPrefersExplicitResultOverLogs() throws {
        let store = ScriptStore(rootURL: rootURL)
        let script = try store.createScript(
            name: "Shortcut Result",
            template: """
            console.log("internal log")
            $result = "shortcut callback"
            console.log("more logs")
            """
        )

        let summary = try ToolaShortcutRunner.run(
            scriptId: script.id,
            input: "",
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard(),
            httpClient: StubHTTPClient()
        )

        XCTAssertEqual(summary, "shortcut callback")
    }

    func testShortcutRunnerExportsRunResultForDiagnostics() throws {
        let store = ScriptStore(rootURL: rootURL)
        let script = try store.createScript(
            name: "Shortcut Export",
            template: """
            console.log("diagnostic log")
            $result = "diagnostic callback"
            """
        )

        let summary = try ToolaShortcutRunner.run(
            scriptId: script.id,
            input: "",
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard(),
            httpClient: StubHTTPClient()
        )

        XCTAssertEqual(summary, "diagnostic callback")
        let exportsURL = rootURL.appendingPathComponent("exports", isDirectory: true)
        let exportFiles = try FileManager.default.contentsOfDirectory(at: exportsURL, includingPropertiesForKeys: nil)
        let exportText = try XCTUnwrap(exportFiles.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first)
        XCTAssertTrue(exportText.contains("Shortcut Output:\ndiagnostic callback"))
        XCTAssertTrue(exportText.contains("INFO diagnostic log"))
    }

    func testExportLatestShortcutRunResultSelectsNewestDiagnosticFile() throws {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )
        let exportsURL = rootURL.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportsURL, withIntermediateDirectories: true)

        let olderURL = exportsURL.appendingPathComponent("Toola-RunResult-old-20260706-120000.txt")
        let newerURL = exportsURL.appendingPathComponent("Toola-RunResult-new-20260706-121000.txt")
        try Data("old".utf8).write(to: olderURL)
        try Data("new".utf8).write(to: newerURL)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: olderURL.path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2_000)], ofItemAtPath: newerURL.path)

        model.exportLatestShortcutRunResult()

        XCTAssertEqual(model.exportFile?.url, newerURL)
    }

    func testExportLatestShortcutRunResultShowsToastWhenNoDiagnosticsExist() {
        let model = AppModel(
            documents: rootURL,
            permissionStore: InMemoryPermissionStore(),
            clipboard: InMemoryClipboard()
        )

        model.exportLatestShortcutRunResult()

        XCTAssertNil(model.exportFile)
        XCTAssertEqual(model.toastMessage, "No shortcut run result to export")
    }

    func testShortcutRunnerReturnsExplicitResultEvenWhenLogsContainRecoverableErrors() throws {
        let store = ScriptStore(rootURL: rootURL)
        var script = try store.createScript(
            name: "Shortcut Recovered Error",
            template: """
            $http.get("https://example.com/fails")
            $result = "recovered callback"
            """
        )
        script.manifest.permissions = [.network]
        try store.saveScript(script)

        let permissionStore = InMemoryPermissionStore()
        permissionStore.setDecision(.allowed, scriptId: script.id, permission: .network)

        let summary = try ToolaShortcutRunner.run(
            scriptId: script.id,
            input: "",
            documents: rootURL,
            permissionStore: permissionStore,
            clipboard: InMemoryClipboard(),
            httpClient: FailingHTTPClient()
        )

        XCTAssertEqual(summary, "recovered callback")
    }

    func testShortcutRunnerUsesInjectedSystemActionsForOpenURL() throws {
        let store = ScriptStore(rootURL: rootURL)
        var script = try store.createScript(
            name: "Shortcut Open URL",
            template: #"console.log($app.openURL("toola://shortcut"))"#
        )
        script.manifest.permissions = [.device]
        try store.saveScript(script)

        let permissionStore = InMemoryPermissionStore()
        permissionStore.setDecision(.allowed, scriptId: script.id, permission: .device)
        let systemActions = RecordingSystemActions()

        let summary = try ToolaShortcutRunner.run(
            scriptId: script.id,
            input: "",
            documents: rootURL,
            permissionStore: permissionStore,
            clipboard: InMemoryClipboard(),
            httpClient: StubHTTPClient(),
            systemActions: systemActions
        )

        XCTAssertEqual(summary, "true")
        XCTAssertEqual(systemActions.openedURLs, ["toola://shortcut"])
    }

    func testShortcutIntentsExposeForegroundAndBackgroundRunModes() {
        XCTAssertTrue(RunToolaScriptIntent.openAppWhenRun)
        XCTAssertFalse(RunToolaScriptInBackgroundIntent.openAppWhenRun)
    }

    func testShortcutIntentDescriptionsWarnAboutSystemTimeouts() throws {
        let appIntentsURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Toola/AppIntents.swift")
        let source = try String(contentsOf: appIntentsURL, encoding: .utf8)

        XCTAssertTrue(source.contains("Shortcuts may time out while waiting for long-running scripts"))
        XCTAssertTrue(source.contains("Keep synchronous runs short or export the latest diagnostic result from Toola Settings"))
    }

    func testShortcutSystemActionsDispatchesOpenURLOnMainActor() async throws {
        var openedURLs: [String] = []
        let systemActions = ShortcutSystemActions { url in
            XCTAssertTrue(Thread.isMainThread)
            openedURLs.append(url.absoluteString)
        }

        XCTAssertTrue(systemActions.open(url: "toola://shortcut"))

        for _ in 0..<20 where openedURLs.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }

        XCTAssertEqual(openedURLs, ["toola://shortcut"])
    }

    private func jsonObject(_ json: String) -> [String: Any]? {
        guard let data = json.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

private final class RecordingSystemActions: ToolaSystemActions, @unchecked Sendable {
    var brightness: Double = 0
    var volume: Double = 0
    private(set) var openedURLs: [String] = []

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

private struct SlowHTTPClient: ToolaHTTPClient {
    func get(_ url: String) throws -> String {
        Thread.sleep(forTimeInterval: 1)
        return "slow response"
    }

    func post(_ url: String, body: String?) throws -> String {
        Thread.sleep(forTimeInterval: 1)
        return "slow response"
    }

    func download(_ url: String) throws -> String {
        Thread.sleep(forTimeInterval: 1)
        return "slow response"
    }
}

private struct FailingHTTPClient: ToolaHTTPClient {
    func get(_ url: String) throws -> String {
        throw URLError(.cannotConnectToHost)
    }

    func post(_ url: String, body: String?) throws -> String {
        throw URLError(.cannotConnectToHost)
    }

    func download(_ url: String) throws -> String {
        throw URLError(.cannotConnectToHost)
    }
}
