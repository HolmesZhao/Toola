import AppIntents
import Foundation
import UIKit

struct ToolaScriptEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Toola Script")
    static let defaultQuery = ToolaScriptQuery()

    let id: String
    let name: String
    let folderPath: String

    var displayRepresentation: DisplayRepresentation {
        if folderPath.isEmpty {
            return DisplayRepresentation(title: "\(name)")
        }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(folderPath)")
    }
}

struct ToolaScriptQuery: EntityStringQuery {
    func entities(for identifiers: [ToolaScriptEntity.ID]) async throws -> [ToolaScriptEntity] {
        try loadEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ToolaScriptEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return try loadEntities() }
        return try loadEntities().filter {
            $0.name.lowercased().contains(needle) || $0.folderPath.lowercased().contains(needle)
        }
    }

    func suggestedEntities() async throws -> [ToolaScriptEntity] {
        try loadEntities()
    }

    private func loadEntities() throws -> [ToolaScriptEntity] {
        try ScriptStore(rootURL: ToolaShortcutRunner.defaultDocumentsURL)
            .loadScripts()
            .map {
                ToolaScriptEntity(
                    id: $0.id,
                    name: $0.manifest.name,
                    folderPath: $0.manifest.folderPath
                )
            }
    }
}

struct RunToolaScriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Toola Script"
    static let description = IntentDescription("Run a Toola script with optional input from Shortcuts. Shortcuts may time out while waiting for long-running scripts. Keep synchronous runs short or export the latest diagnostic result from Toola Settings.")
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Script")
    var script: ToolaScriptEntity

    @Parameter(title: "Input")
    var input: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let summary = try await ToolaShortcutRunner.runFromIntent(scriptId: script.id, input: input ?? "")
        return .result(value: summary)
    }
}

struct RunToolaScriptInBackgroundIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Toola Script in Background"
    static let description = IntentDescription("Run a Toola script from Shortcuts without opening Toola first. Shortcuts may time out while waiting for long-running scripts. Keep synchronous runs short or export the latest diagnostic result from Toola Settings.")
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Script")
    var script: ToolaScriptEntity

    @Parameter(title: "Input")
    var input: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let summary = try await ToolaShortcutRunner.runFromIntent(scriptId: script.id, input: input ?? "")
        return .result(value: summary)
    }
}

struct ToolaShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RunToolaScriptIntent(),
            phrases: [
                "Run a script in \(.applicationName)",
                "Run \(.applicationName) script"
            ],
            shortTitle: "Run Script",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: RunToolaScriptInBackgroundIntent(),
            phrases: [
                "Run a script quietly in \(.applicationName)",
                "Run \(.applicationName) script quietly"
            ],
            shortTitle: "Run Script Quietly",
            systemImageName: "play.circle"
        )
    }
}

enum ToolaShortcutRunner {
    static var defaultDocumentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func runFromIntent(scriptId: String, input: String) async throws -> String {
        let deviceInfoProvider = await MainActor.run {
            AppDeviceInfoProvider()
        }
        let appInfo = await MainActor.run {
            shortcutAppInfo()
        }

        return try await Task.detached(priority: .userInitiated) {
            try runPrepared(
                scriptId: scriptId,
                input: input,
                deviceInfoProvider: deviceInfoProvider,
                appInfo: appInfo
            )
        }.value
    }

    static func run(
        scriptId: String,
        input: String,
        documents: URL = defaultDocumentsURL,
        permissionStore: PermissionStore = UserDefaultsPermissionStore(),
        clipboard: ToolaClipboard = SystemClipboard(),
        httpClient: ToolaHTTPClient = URLSessionHTTPClient(),
        systemActions: ToolaSystemActions = ShortcutSystemActions()
    ) throws -> String {
        try runPrepared(
            scriptId: scriptId,
            input: input,
            documents: documents,
            permissionStore: permissionStore,
            clipboard: clipboard,
            httpClient: httpClient,
            systemActions: systemActions,
            deviceInfoProvider: StaticDeviceInfoProvider(),
            appInfo: ToolaAppInfo()
        )
    }

    private static func runPrepared(
        scriptId: String,
        input: String,
        documents: URL = defaultDocumentsURL,
        permissionStore: PermissionStore = UserDefaultsPermissionStore(),
        clipboard: ToolaClipboard = SystemClipboard(),
        httpClient: ToolaHTTPClient = URLSessionHTTPClient(),
        systemActions: ToolaSystemActions = ShortcutSystemActions(),
        deviceInfoProvider: ToolaDeviceInfoProvider,
        appInfo: ToolaAppInfo
    ) throws -> String {
        let store = ScriptStore(rootURL: documents)
        let scripts = try store.loadScripts()
        guard let script = scripts.first(where: { $0.id == scriptId }) else {
            throw ToolaShortcutRunnerError.scriptNotFound
        }

        let result = ScriptRuntime().run(
            script: script,
            environment: ScriptRuntimeEnvironment(
                permissionManager: PermissionManager(store: permissionStore),
                storage: ToolaStorage(rootURL: documents),
                clipboard: clipboard,
                httpClient: httpClient,
                deviceInfoProvider: deviceInfoProvider,
                systemActions: systemActions,
                appInfo: appInfo,
                shortcutInput: input
            )
        )
        saveShortcutRunResult(result, documents: documents)

        if let shortcutOutput = result.shortcutOutput {
            return shortcutOutput
        }

        if result.success {
            let output = result.logs
                .filter { $0.level == .info }
                .map(\.message)
                .joined(separator: "\n")
            return output.isEmpty ? "Script completed" : output
        }

        let errorOutput = result.logs
            .filter { $0.level == .error }
            .map(\.message)
            .joined(separator: "\n")
        throw ToolaShortcutRunnerError.scriptFailed(errorOutput.isEmpty ? "Script failed" : errorOutput)
    }

    private static func saveShortcutRunResult(_ result: RunResult, documents: URL) {
        do {
            let exportRoot = documents.appendingPathComponent("exports", isDirectory: true)
            try FileManager.default.createDirectory(at: exportRoot, withIntermediateDirectories: true)
            let exportURL = exportRoot.appendingPathComponent(result.exportFileName, isDirectory: false)
            try Data(result.exportText.utf8).write(to: exportURL, options: .atomic)
        } catch {
            // Shortcut output should not fail just because the diagnostic export failed.
        }
    }

    @MainActor
    private static func shortcutAppInfo() -> ToolaAppInfo {
        ToolaAppInfo(
            theme: "auto",
            minSDKVer: "1.0.0",
            minOSVer: "16.0",
            bundleID: Bundle.main.bundleIdentifier ?? "com.local.Toola",
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0",
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1",
            idleTimerDisabled: UIApplication.shared.isIdleTimerDisabled,
            isDebugging: false,
            env: 0,
            widgetIndex: -1,
            rotateDisabled: false
        )
    }
}

final class ShortcutSystemActions: ToolaSystemActions, @unchecked Sendable {
    typealias URLOpener = @MainActor @Sendable (URL) -> Void

    var brightness: Double = 0
    var volume: Double = 0
    private let openURL: URLOpener

    init(openURL: @escaping URLOpener = { url in
        UIApplication.shared.open(url)
    }) {
        self.openURL = openURL
    }

    func open(url: String) -> Bool {
        guard let target = URL(string: url) else { return false }
        Task { @MainActor [openURL] in
            openURL(target)
        }
        return true
    }

    func preview(imageBase64: String) -> Bool {
        false
    }

    func exportToFiles(name: String, text: String?, data: String?) -> Bool {
        false
    }
}

enum ToolaShortcutRunnerError: LocalizedError {
    case scriptNotFound
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .scriptNotFound:
            "Script not found."
        case .scriptFailed(let message):
            message
        }
    }
}
