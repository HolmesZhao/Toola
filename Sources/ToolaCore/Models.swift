import Foundation

public enum Permission: String, Codable, CaseIterable, Identifiable, Sendable {
    case ui
    case clipboard
    case network
    case storage
    case file
    case share
    case device
    case keychain
    case wda

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ui: "UI"
        case .clipboard: "Clipboard"
        case .network: "Network"
        case .storage: "Storage"
        case .file: "File"
        case .share: "Share"
        case .device: "Device"
        case .keychain: "Keychain"
        case .wda: "WDA"
        }
    }
}

public enum PermissionDecision: String, Codable, Sendable {
    case prompt
    case allowed
    case denied
}

public enum LogLevel: String, Codable, Sendable {
    case info
    case warning
    case error
    case network
    case permission
}

public enum DiagnosticSeverity: String, Codable, Sendable {
    case error
}

public struct SyntaxDiagnostic: Codable, Equatable, Sendable {
    public var severity: DiagnosticSeverity
    public var message: String

    public init(severity: DiagnosticSeverity = .error, message: String) {
        self.severity = severity
        self.message = message
    }
}

public struct ScriptManifest: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var version: String
    public var author: String
    public var description: String
    public var entry: String
    public var createdAt: Date
    public var updatedAt: Date
    public var permissions: [Permission]
    public var tags: [String]
    public var favorite: Bool
    public var folderPath: String

    public init(
        id: String = UUID().uuidString,
        name: String,
        version: String = "1.0.0",
        author: String = "Me",
        description: String = "",
        entry: String = "main.js",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        permissions: [Permission] = [],
        tags: [String] = [],
        favorite: Bool = false,
        folderPath: String = ""
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.author = author
        self.description = description
        self.entry = entry
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.permissions = permissions
        self.tags = tags
        self.favorite = favorite
        self.folderPath = folderPath
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case version
        case author
        case description
        case entry
        case createdAt
        case updatedAt
        case permissions
        case tags
        case favorite
        case folderPath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decode(String.self, forKey: .version)
        author = try container.decode(String.self, forKey: .author)
        description = try container.decode(String.self, forKey: .description)
        entry = try container.decode(String.self, forKey: .entry)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        permissions = try container.decode([Permission].self, forKey: .permissions)
        tags = try container.decode([String].self, forKey: .tags)
        favorite = try container.decode(Bool.self, forKey: .favorite)
        folderPath = try container.decodeIfPresent(String.self, forKey: .folderPath) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(version, forKey: .version)
        try container.encode(author, forKey: .author)
        try container.encode(description, forKey: .description)
        try container.encode(entry, forKey: .entry)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(permissions, forKey: .permissions)
        try container.encode(tags, forKey: .tags)
        try container.encode(favorite, forKey: .favorite)
        try container.encode(folderPath, forKey: .folderPath)
    }
}

public struct Script: Identifiable, Equatable, Sendable {
    public var manifest: ScriptManifest
    public var code: String
    public var directoryURL: URL?

    public var id: String { manifest.id }

    public init(manifest: ScriptManifest, code: String, directoryURL: URL? = nil) {
        self.manifest = manifest
        self.code = code
        self.directoryURL = directoryURL
    }
}

public struct LogEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var scriptId: String
    public var level: LogLevel
    public var message: String
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        scriptId: String,
        level: LogLevel,
        message: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.scriptId = scriptId
        self.level = level
        self.message = message
        self.createdAt = createdAt
    }
}

public struct RunResult: Equatable, Sendable {
    public var scriptId: String
    public var logs: [LogEntry]
    public var startedAt: Date
    public var endedAt: Date
    public var success: Bool
    public var shortcutOutput: String?

    public var duration: TimeInterval {
        endedAt.timeIntervalSince(startedAt)
    }

    public init(
        scriptId: String,
        logs: [LogEntry],
        startedAt: Date,
        endedAt: Date,
        success: Bool,
        shortcutOutput: String? = nil
    ) {
        self.scriptId = scriptId
        self.logs = logs
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.success = success
        self.shortcutOutput = shortcutOutput
    }
}

public extension RunResult {
    var exportText: String {
        var lines = [
            "Toola Run Result",
            "Status: \(success ? "Success" : "Failed")",
            "Script ID: \(scriptId)",
            "Started At: \(Self.exportDateFormatter.string(from: startedAt))",
            "Ended At: \(Self.exportDateFormatter.string(from: endedAt))",
            "Duration: \(String(format: "%.3fs", duration))",
            ""
        ]

        if let shortcutOutput {
            lines.append("Shortcut Output:")
            lines.append(shortcutOutput)
            lines.append("")
        }

        lines.append("Logs:")

        if logs.isEmpty {
            lines.append("No logs")
        } else {
            lines.append(contentsOf: logs.map { log in
                "[\(Self.exportDateFormatter.string(from: log.createdAt))] \(log.level.rawValue.uppercased()) \(log.message)"
            })
        }

        return lines.joined(separator: "\n")
    }

    var exportFileName: String {
        let timestamp = Self.exportFileDateFormatter.string(from: startedAt)
        return "Toola-RunResult-\(scriptId)-\(timestamp).txt"
    }

    private static var exportDateFormatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }

    private static var exportFileDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }
}

public extension JSONEncoder {
    static var toola: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

public extension JSONDecoder {
    static var toola: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
