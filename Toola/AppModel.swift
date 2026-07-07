import Foundation
import SwiftUI
import UIKit
import Darwin

@MainActor
final class AppModel: ObservableObject {
    @Published var scripts: [Script] = []
    @Published var directories: [String] = []
    @Published var query = ""
    @Published var latestResult: RunResult?
    @Published var isShowingAlert = false
    @Published var alertMessage = ""
    @Published var permissionRequest: PermissionRequest?
    @Published var toastMessage: String?
    @Published var lastErrorMessage: String?
    @Published var exportFile: PendingExportFile?
    @Published var previewImage: PendingPreviewImage?
    @Published private(set) var runningScriptIds: Set<String> = []
    @Published var webServerAddress: String?
    @Published var isWebServerStarting = false

    private let store: ScriptStore
    private let permissionManager: PermissionManager
    private let storage: ToolaStorage
    private let clipboard: ToolaClipboard
    private let httpClientFactory: () -> ToolaHTTPClient
    private var webServer: LocalScriptWebServer?

    init(
        documents: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0],
        permissionStore: PermissionStore = UserDefaultsPermissionStore(),
        clipboard: ToolaClipboard = SystemClipboard(),
        httpClientFactory: @escaping () -> ToolaHTTPClient = AppModel.defaultHTTPClient
    ) {
        self.store = ScriptStore(rootURL: documents)
        self.permissionManager = PermissionManager(store: permissionStore)
        self.storage = ToolaStorage(rootURL: documents)
        self.clipboard = clipboard
        self.httpClientFactory = httpClientFactory
    }

    var visibleScripts: [Script] {
        visibleScripts(in: nil)
    }

    var rootFolders: [ScriptFolderSummary] {
        let grouped = Dictionary(grouping: scripts.filter { !$0.manifest.folderPath.isEmpty }) {
            $0.manifest.folderPath
        }
        let paths = Set(directories).union(grouped.keys)
        return paths.map { folderPath in
            ScriptFolderSummary(path: folderPath, count: grouped[folderPath]?.count ?? 0)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var isFilteringScripts: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func visibleScripts(in folderPath: String?) -> [Script] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let scoped: [Script]
        if let folderPath {
            scoped = scripts.filter { $0.manifest.folderPath == folderPath }
        } else if trimmed.isEmpty {
            scoped = scripts.filter { $0.manifest.folderPath.isEmpty }
        } else {
            scoped = scripts
        }

        guard !trimmed.isEmpty else { return scoped }
        let needle = trimmed.lowercased()
        return scoped.filter { script in
            script.manifest.name.lowercased().contains(needle)
                || script.manifest.description.lowercased().contains(needle)
                || script.manifest.tags.contains { $0.lowercased().contains(needle) }
                || script.manifest.folderPath.lowercased().contains(needle)
                || script.code.lowercased().contains(needle)
        }
    }

    func scripts(in folderPath: String) -> [Script] {
        scripts.filter { $0.manifest.folderPath == folderPath }
    }

    var documentsPath: String {
        store.rootURL.path
    }

    func bootstrap() {
        do {
            if ProcessInfo.processInfo.arguments.contains("-UITestResetData") {
                try resetLocalDataForUITests()
            }
            _ = try store.seedTemplatesIfNeeded()
            try reloadScripts()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func reloadScripts() throws {
        scripts = try store.loadScripts()
        directories = try store.loadDirectories()
        try webServer?.refreshFromStore()
    }

    func createScript(name: String? = nil, folderPath: String = "") -> Script? {
        do {
            let requestedName = normalizedName(name) ?? uniqueScriptName()
            guard canUseScriptName(requestedName, folderPath: folderPath) else {
                reportError(duplicateScriptMessage(name: requestedName, folderPath: folderPath))
                return nil
            }
            let script = try store.createScript(
                name: requestedName,
                template: ScriptTemplates.blank.code,
                folderPath: folderPath
            )
            try reloadScripts()
            return scripts.first { $0.id == script.id } ?? script
        } catch {
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    func createDirectory(name: String? = nil) -> ScriptFolderSummary? {
        do {
            let requestedName = normalizedName(name) ?? uniqueDirectoryName()
            guard canUseDirectoryName(requestedName) else {
                reportError("A directory named \(requestedName) already exists.")
                return nil
            }
            let path = try store.createDirectory(path: requestedName)
            try reloadScripts()
            return rootFolders.first { $0.path == path } ?? ScriptFolderSummary(path: path, count: 0)
        } catch {
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    func saveScript(_ script: Script) {
        do {
            try store.saveScript(script)
            try reloadScripts()
            showToast("Saved")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func deleteScript(_ script: Script) {
        do {
            try store.deleteScript(id: script.id)
            try storage.removeAll(scriptId: script.id)
            permissionManager.reset(scriptId: script.id)
            try reloadScripts()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func deleteDirectory(path: String) {
        do {
            let deletedScripts = try store.deleteDirectory(path: path)
            for script in deletedScripts {
                try storage.removeAll(scriptId: script.id)
                permissionManager.reset(scriptId: script.id)
            }
            try reloadScripts()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func renameScript(_ script: Script, name: String) {
        guard let renamed = normalizedName(name) else { return }
        guard canUseScriptName(renamed, folderPath: script.manifest.folderPath, excludingScriptId: script.id) else {
            reportError(duplicateScriptMessage(name: renamed, folderPath: script.manifest.folderPath))
            return
        }
        do {
            var updated = script
            updated.manifest.name = renamed
            try store.saveScript(updated)
            try reloadScripts()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func renameDirectory(path: String, name: String) {
        guard let renamed = normalizedName(name) else { return }
        do {
            _ = try store.renameDirectory(path: path, newPath: renamed)
            try reloadScripts()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func duplicateScript(_ script: Script) -> Script? {
        do {
            let duplicate = try store.duplicateScript(id: script.id)
            try reloadScripts()
            return scripts.first { $0.id == duplicate.id } ?? duplicate
        } catch {
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    func toggleFavorite(_ script: Script) {
        var updated = script
        updated.manifest.favorite.toggle()
        saveScript(updated)
    }

    func runScript(_ script: Script) {
        let missing = script.manifest.permissions.filter {
            permissionManager.decision(for: script.id, permission: $0) == .prompt
        }
        if let permission = missing.first {
            showToast("Allow \(permission.title) in Permissions")
            return
        }

        runningScriptIds.insert(script.id)
        let scriptTargets = scripts
        let environment = ScriptRuntimeEnvironment(
            permissionManager: permissionManager,
            storage: storage,
            clipboard: clipboard,
            httpClient: makeHTTPClient(),
            deviceInfoProvider: AppDeviceInfoProvider(),
            systemActions: AppSystemActions(
                model: self,
                exportRoot: store.rootURL.appendingPathComponent("exports", isDirectory: true)
            ),
            appInfo: ToolaAppInfo(
                theme: "auto",
                minSDKVer: "1.0.0",
                minOSVer: "16.0",
                bundleID: Bundle.main.bundleIdentifier ?? "com.local.Toola",
                version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0",
                build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1",
                idleTimerDisabled: UIApplication.shared.isIdleTimerDisabled,
                isDebugging: Self.isDebugBuild,
                env: 0,
                widgetIndex: -1,
                rotateDisabled: false
            ),
            scriptRunner: AppScriptRunner(
                scripts: scriptTargets
            ),
            alertHandler: { [weak self] message in
                DispatchQueue.main.async {
                    self?.alertMessage = message
                    self?.isShowingAlert = true
                }
            },
            toastHandler: { [weak self] message in
                DispatchQueue.main.async {
                    self?.showToast(message)
                }
            }
        )

        DispatchQueue.global(qos: .userInitiated).async {
            let result = ScriptRuntime().run(script: script, environment: environment)
            DispatchQueue.main.async { [weak self] in
                self?.runningScriptIds.remove(script.id)
                self?.latestResult = result
                self?.showToast(result.success ? "Run complete" : "Run failed")
            }
        }
    }

    func setPermission(_ decision: PermissionDecision, script: Script, permission: Permission) {
        permissionManager.setDecision(decision, scriptId: script.id, permission: permission)
        switch decision {
        case .allowed:
            showToast("\(permission.title) allowed")
        case .denied:
            showToast("\(permission.title) denied")
        case .prompt:
            break
        }
    }

    func resolvePermissionRequest(_ request: PermissionRequest, decision: PermissionDecision) {
        permissionManager.setDecision(decision, scriptId: request.scriptId, permission: request.permission)
        showToast(decision == .allowed ? "Permission allowed" : "Permission denied")
    }

    func decision(script: Script, permission: Permission) -> PermissionDecision {
        permissionManager.decision(for: script.id, permission: permission)
    }

    func clearLatestResult() {
        latestResult = nil
    }

    func exportRunResult(_ result: RunResult) {
        do {
            let exportRoot = store.rootURL.appendingPathComponent("exports", isDirectory: true)
            try FileManager.default.createDirectory(at: exportRoot, withIntermediateDirectories: true)
            let exportURL = exportRoot.appendingPathComponent(sanitizedFileName(result.exportFileName), isDirectory: false)
            try Data(result.exportText.utf8).write(to: exportURL, options: .atomic)
            exportFile = PendingExportFile(url: exportURL)
        } catch {
            lastErrorMessage = error.localizedDescription
            showToast("Export failed")
        }
    }

    func exportLatestShortcutRunResult() {
        let exportRoot = store.rootURL.appendingPathComponent("exports", isDirectory: true)

        do {
            guard FileManager.default.fileExists(atPath: exportRoot.path) else {
                showToast("No shortcut run result to export")
                return
            }

            let files = try FileManager.default.contentsOfDirectory(
                at: exportRoot,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            let runResultFiles = files.filter { url in
                url.lastPathComponent.hasPrefix("Toola-RunResult-") && url.pathExtension == "txt"
            }
            guard let latest = try runResultFiles.max(by: { lhs, rhs in
                try modificationDate(for: lhs) < modificationDate(for: rhs)
            }) else {
                showToast("No shortcut run result to export")
                return
            }

            exportFile = PendingExportFile(url: latest)
        } catch {
            lastErrorMessage = error.localizedDescription
            showToast("Export failed")
        }
    }

    func exportDocumentationMarkdown(markdown: String? = nil, html: String? = nil) {
        do {
            let resolvedMarkdown: String
            if let markdown, !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                resolvedMarkdown = markdown
            } else if let html {
                resolvedMarkdown = DocumentationMarkdownRenderer().render(html: html)
            } else if let guideURL = Bundle.main.url(forResource: "ToolaJavaScriptGuide", withExtension: "html") {
                let html = try String(contentsOf: guideURL, encoding: .utf8)
                resolvedMarkdown = DocumentationMarkdownRenderer().render(html: html)
            } else {
                throw CocoaError(.fileNoSuchFile)
            }

            let exportRoot = store.rootURL.appendingPathComponent("exports", isDirectory: true)
            try FileManager.default.createDirectory(at: exportRoot, withIntermediateDirectories: true)
            let exportURL = exportRoot.appendingPathComponent("Toola-JavaScript-Guide.md", isDirectory: false)
            try Data(resolvedMarkdown.utf8).write(to: exportURL, options: .atomic)
            exportFile = PendingExportFile(url: exportURL)
        } catch {
            lastErrorMessage = error.localizedDescription
            showToast("Export failed")
        }
    }

    private func modificationDate(for url: URL) throws -> Date {
        try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
    }

    func isRunning(_ script: Script) -> Bool {
        runningScriptIds.contains(script.id)
    }

    func validateSyntax(_ code: String) -> SyntaxDiagnostic? {
        ScriptRuntime().validateSyntax(code)
    }

    func webServerPreviewResponse(method: String, path: String, body: String = "") -> ScriptWebServerResponse {
        ScriptWebServerResponse(
            statusCode: 410,
            contentType: "application/json; charset=utf-8",
            body: #"{"error":"Toola now uses GCDWebDAVServer. Start the server and connect to its root URL with a WebDAV client."}"#
        )
    }

    var isWebServerRunning: Bool {
        webServerAddress != nil
    }

    func toggleWebServer() {
        if isWebServerRunning || isWebServerStarting {
            stopWebServer()
        } else {
            startWebServer()
        }
    }

    func startWebServer() {
        guard webServer == nil else { return }
        let server = LocalScriptWebServer(
            store: store,
            mirrorRootURL: store.rootURL.appendingPathComponent("webdav", isDirectory: true),
            onScriptsChanged: { [weak self] in
                DispatchQueue.main.async {
                    try? self?.reloadScripts()
                }
            }
        )
        webServer = server
        isWebServerStarting = true
        do {
            try server.start { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isWebServerStarting = false
                    switch result {
                    case .success(let port):
                        self.webServerAddress = "http://\(self.localWebServerHost()):\(port)"
                        self.showToast("Web server started")
                    case .failure(let error):
                        self.webServer = nil
                        self.reportError(error.localizedDescription)
                    }
                }
            }
        } catch {
            webServer = nil
            isWebServerStarting = false
            reportError(error.localizedDescription)
        }
    }

    func stopWebServer() {
        webServer?.stop()
        webServer = nil
        webServerAddress = nil
        isWebServerStarting = false
        showToast("Web server stopped")
    }

    func showToast(_ message: String) {
        withAnimation {
            toastMessage = message
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            withAnimation {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }

    private func reportError(_ message: String) {
        lastErrorMessage = message
        showToast(message)
    }

    private func makeHTTPClient() -> ToolaHTTPClient {
        httpClientFactory()
    }

    nonisolated private static func defaultHTTPClient() -> ToolaHTTPClient {
        if ProcessInfo.processInfo.arguments.contains("-UITestStubHTTPClient") {
            return StubHTTPClient()
        }
        if ProcessInfo.processInfo.arguments.contains("-UITestSlowHTTPClient") {
            return SlowUITestHTTPClient()
        }
        return URLSessionHTTPClient()
    }

    nonisolated private static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private func uniqueScriptName() -> String {
        let base = "New Script"
        var name = base
        var index = 2
        let names = Set(scripts.map(\.manifest.name))
        while names.contains(name) {
            name = "\(base) \(index)"
            index += 1
        }
        return name
    }

    private func normalizedName(_ name: String?) -> String? {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func uniqueDirectoryName() -> String {
        let base = "New Directory"
        var name = base
        var index = 2
        let names = Set(rootFolders.map(\.name))
        while names.contains(name) {
            name = "\(base) \(index)"
            index += 1
        }
        return name
    }

    private func canUseScriptName(_ name: String, folderPath: String, excludingScriptId: String? = nil) -> Bool {
        !scripts.contains { script in
            script.id != excludingScriptId
                && script.manifest.folderPath == folderPath
                && script.manifest.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private func canUseDirectoryName(_ name: String) -> Bool {
        !rootFolders.contains { folder in
            folder.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private func duplicateScriptMessage(name: String, folderPath: String) -> String {
        if folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "A script named \(name) already exists."
        }
        return "A script named \(name) already exists in \(folderPath)."
    }

    private func localWebServerHost() -> String {
        if ProcessInfo.processInfo.arguments.contains("-UITestResetData") {
            return "127.0.0.1"
        }

        var address = "127.0.0.1"
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else {
            return address
        }
        defer { freeifaddrs(interfaces) }

        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            let interface = current.pointee
            guard let socketAddress = interface.ifa_addr else { continue }
            let flags = Int32(interface.ifa_flags)
            guard
                flags & IFF_UP == IFF_UP,
                flags & IFF_LOOPBACK == 0,
                socketAddress.pointee.sa_family == UInt8(AF_INET)
            else {
                continue
            }

            let name = String(cString: interface.ifa_name)
            guard name == "en0" || name == "en1" else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                socketAddress,
                socklen_t(socketAddress.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            if result == 0 {
                let end = hostname.firstIndex(of: 0) ?? hostname.endIndex
                let bytes = hostname[..<end].map { UInt8(bitPattern: $0) }
                address = String(decoding: bytes, as: UTF8.self)
                break
            }
        }
        return address
    }

    private func sanitizedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:")
            .union(.newlines)
            .union(.controlCharacters)
        let parts = name.components(separatedBy: invalid).filter { !$0.isEmpty }
        return parts.isEmpty ? "Toola-RunResult.txt" : parts.joined(separator: "-")
    }

    private func resetLocalDataForUITests() throws {
        let fileManager = FileManager.default
        let scriptURL = store.rootURL.appendingPathComponent("scripts", isDirectory: true)
        let storageURL = store.rootURL.appendingPathComponent("storage", isDirectory: true)
        if fileManager.fileExists(atPath: scriptURL.path) {
            try fileManager.removeItem(at: scriptURL)
        }
        if fileManager.fileExists(atPath: storageURL.path) {
            try fileManager.removeItem(at: storageURL)
        }
        latestResult = nil
    }
}

private struct DocumentationMarkdownRenderer {
    func render(html: String) -> String {
        var working = html
        working = remove(pattern: #"(?is)<script\b[^>]*>.*?</script>"#, from: working)
        working = remove(pattern: #"(?is)<style\b[^>]*>.*?</style>"#, from: working)
        working = remove(pattern: #"(?is)<nav\b[^>]*>.*?</nav>"#, from: working)
        working = remove(pattern: #"(?is)<div class="language-toggle"[^>]*>.*?</div>"#, from: working)
        working = replaceCodeBlocks(in: working)
        working = replace(pattern: #"(?is)<h1[^>]*>(.*?)</h1>"#, in: working) { "# \(plainText($0))\n\n" }
        working = replace(pattern: #"(?is)<h2[^>]*>(.*?)</h2>"#, in: working) { "## \(plainText($0))\n\n" }
        working = replace(pattern: #"(?is)<h3[^>]*>(.*?)</h3>"#, in: working) { "### \(plainText($0))\n\n" }
        working = replace(pattern: #"(?is)<p[^>]*>(.*?)</p>"#, in: working) { "\(inlineText($0))\n\n" }
        working = replace(pattern: #"(?is)<code[^>]*>(.*?)</code>"#, in: working) { "`\(plainText($0))`" }
        working = remove(pattern: #"(?is)<[^>]+>"#, from: working)
        working = decodeEntities(working)
        working = working
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
        working = replace(pattern: #"\n{3,}"#, in: working) { _ in "\n\n" }
        return working.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    private func replaceCodeBlocks(in html: String) -> String {
        let logsConverted = replace(pattern: #"(?is)<pre[^>]*class="[^"]*\blog\b[^"]*"[^>]*>\s*<code[^>]*>(.*?)</code>\s*</pre>"#, in: html) {
            "```text\n\(plainText($0))\n```\n\n"
        }
        return replace(pattern: #"(?is)<pre[^>]*>\s*<code[^>]*>(.*?)</code>\s*</pre>"#, in: logsConverted) {
            "```js\n\(plainText($0))\n```\n\n"
        }
    }

    private func inlineText(_ html: String) -> String {
        let withCode = replace(pattern: #"(?is)<code[^>]*>(.*?)</code>"#, in: html) {
            "`\(plainText($0))`"
        }
        return plainText(withCode)
    }

    private func plainText(_ html: String) -> String {
        decodeEntities(remove(pattern: #"(?is)<[^>]+>"#, from: html))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func remove(pattern: String, from text: String) -> String {
        replace(pattern: pattern, in: text) { _ in "" }
    }

    private func replace(pattern: String, in text: String, transform: (String) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
        var result = text
        for match in matches {
            guard let fullRange = Range(match.range, in: result) else {
                continue
            }
            let capture: String
            if match.numberOfRanges > 1, let captureRange = Range(match.range(at: 1), in: result) {
                capture = String(result[captureRange])
            } else {
                capture = String(result[fullRange])
            }
            result.replaceSubrange(fullRange, with: transform(capture))
        }
        return result
    }

    private func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
}

struct ScriptFolderSummary: Identifiable, Equatable {
    var path: String
    var count: Int

    var id: String { path }

    var name: String {
        path.split(separator: "/").last.map(String.init) ?? path
    }
}

struct PendingExportFile: Identifiable {
    let url: URL

    var id: String {
        url.path
    }
}

struct PendingPreviewImage: Identifiable {
    let id = UUID()
    let data: Data
}

private final class AppSystemActions: ToolaSystemActions, @unchecked Sendable {
    var brightness: Double = 0
    var volume: Double = 0

    private weak var model: AppModel?
    private let exportRoot: URL

    init(model: AppModel, exportRoot: URL) {
        self.model = model
        self.exportRoot = exportRoot
    }

    func open(url: String) -> Bool {
        guard let target = URL(string: url) else { return false }
        Task { @MainActor in
            UIApplication.shared.open(target)
        }
        return true
    }

    func exportToFiles(name: String, text: String?, data: String?) -> Bool {
        do {
            try FileManager.default.createDirectory(at: exportRoot, withIntermediateDirectories: true)
            let safeName = sanitizedFileName(name.isEmpty ? "Export.txt" : name)
            let exportURL = exportRoot.appendingPathComponent(safeName, isDirectory: false)
            let payload = exportData(text: text, data: data)
            try payload.write(to: exportURL, options: .atomic)
            Task { @MainActor [weak model] in
                model?.exportFile = PendingExportFile(url: exportURL)
            }
            return true
        } catch {
            Task { @MainActor [weak model] in
                model?.lastErrorMessage = error.localizedDescription
            }
            return false
        }
    }

    func preview(imageBase64: String) -> Bool {
        guard
            let imageData = previewImageData(from: imageBase64),
            UIImage(data: imageData) != nil
        else {
            Task { @MainActor [weak model] in
                model?.lastErrorMessage = "Invalid preview image data."
                model?.showToast("Preview failed")
            }
            return false
        }

        Task { @MainActor [weak model] in
            model?.previewImage = PendingPreviewImage(data: imageData)
        }
        return true
    }

    private func exportData(text: String?, data: String?) -> Data {
        if let data, let decoded = Data(base64Encoded: data) {
            return decoded
        }
        if let data {
            return Data(data.utf8)
        }
        return Data((text ?? "").utf8)
    }

    private func previewImageData(from imageBase64: String) -> Data? {
        let trimmed = imageBase64.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload: String
        if trimmed.lowercased().hasPrefix("data:"), let commaIndex = trimmed.firstIndex(of: ",") {
            payload = String(trimmed[trimmed.index(after: commaIndex)...])
        } else {
            payload = trimmed
        }
        return Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
    }

    private func sanitizedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:")
            .union(.newlines)
            .union(.controlCharacters)
        let parts = name.components(separatedBy: invalid).filter { !$0.isEmpty }
        return parts.joined(separator: "-")
    }
}

private final class AppScriptRunner: ToolaScriptRunner, @unchecked Sendable {
    private let scripts: [Script]

    init(scripts: [Script]) {
        self.scripts = scripts
    }

    func scriptCode(name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let target = scripts.first(where: { script in
            script.id == trimmed || script.manifest.name == trimmed
        }) else {
            return nil
        }
        return target.code
    }
}

private struct SlowUITestHTTPClient: ToolaHTTPClient {
    func get(_ url: String) throws -> String {
        Thread.sleep(forTimeInterval: 3)
        return "GET \(url)"
    }

    func post(_ url: String, body: String?) throws -> String {
        Thread.sleep(forTimeInterval: 3)
        return "POST \(url) \(body ?? "")"
    }

    func download(_ url: String) throws -> String {
        Thread.sleep(forTimeInterval: 3)
        return "DOWNLOAD \(url)"
    }
}

final class SystemClipboard: ToolaClipboard {
    var text: String {
        get {
            if Thread.isMainThread {
                return UIPasteboard.general.string ?? ""
            }
            return DispatchQueue.main.sync {
                UIPasteboard.general.string ?? ""
            }
        }
        set {
            if Thread.isMainThread {
                UIPasteboard.general.string = newValue
            } else {
                DispatchQueue.main.sync {
                    UIPasteboard.general.string = newValue
                }
            }
        }
    }
}

struct AppDeviceInfoProvider: ToolaDeviceInfoProvider {
    let infoJSON: String
    let networkType: Int
    let spaceJSON: String
    let wlanAddress: String
    let isDarkMode: Bool
    let isIphoneX: Bool
    let isIphonePlus: Bool
    let isIpad: Bool
    let isIpadPro: Bool
    let hasTouchID: Bool
    let hasFaceID: Bool
    let isVoiceOverOn: Bool

    @MainActor init() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let screen = UIScreen.main
        let bounds = screen.bounds
        let batteryLevel = device.batteryLevel >= 0 ? Double(device.batteryLevel) : 1

        infoJSON = Self.jsonString([
            "model": device.model,
            "language": Locale.current.identifier,
            "version": device.systemVersion,
            "name": device.name,
            "screen": [
                "width": Double(bounds.width),
                "height": Double(bounds.height),
                "scale": Double(screen.scale),
                "orientation": device.orientation.rawValue
            ],
            "battery": [
                "state": device.batteryState.rawValue,
                "level": batteryLevel
            ]
        ])

        networkType = 0
        spaceJSON = Self.spaceJSON()
        wlanAddress = ""
        isDarkMode = screen.traitCollection.userInterfaceStyle == .dark
        isIphoneX = UIDevice.current.userInterfaceIdiom == .phone && max(bounds.width, bounds.height) >= 812
        isIphonePlus = UIDevice.current.userInterfaceIdiom == .phone && max(bounds.width, bounds.height) >= 736
        isIpad = UIDevice.current.userInterfaceIdiom == .pad
        isIpadPro = UIDevice.current.userInterfaceIdiom == .pad && max(bounds.width, bounds.height) >= 1024
        hasTouchID = false
        hasFaceID = false
        isVoiceOverOn = UIAccessibility.isVoiceOverRunning
    }

    func taptic(level: Int) {
        Task { @MainActor in
            let style: UIImpactFeedbackGenerator.FeedbackStyle = switch level {
            case 0: .light
            case 1: .medium
            default: .heavy
            }
            UIImpactFeedbackGenerator(style: style).impactOccurred()
        }
    }

    private static func spaceJSON() -> String {
        let documentURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let resourceValues = try? documentURL.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        )
        let diskFree = Int64(resourceValues?.volumeAvailableCapacityForImportantUsage ?? 1)
        let diskTotal = Int64(resourceValues?.volumeTotalCapacity ?? 1)
        let memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
        let memoryFree = max(memoryTotal / 4, 1)

        return jsonString([
            "disk": [
                "free": ["bytes": max(diskFree, 1), "string": byteString(max(diskFree, 1))],
                "total": ["bytes": max(diskTotal, 1), "string": byteString(max(diskTotal, 1))]
            ],
            "memory": [
                "free": ["bytes": memoryFree, "string": byteString(memoryFree)],
                "total": ["bytes": memoryTotal, "string": byteString(memoryTotal)]
            ]
        ])
    }

    private static func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private static func jsonString(_ object: [String: Any]) -> String {
        guard
            JSONSerialization.isValidJSONObject(object),
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }
}

struct PermissionRequest: Identifiable {
    var scriptId: String
    var scriptName: String
    var permission: Permission

    var id: String {
        "\(scriptId)-\(permission.rawValue)"
    }
}
