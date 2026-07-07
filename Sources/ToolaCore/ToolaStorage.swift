import Foundation

public struct ToolaStorage: Sendable {
    public let rootURL: URL

    private var storageURL: URL {
        rootURL.appendingPathComponent("storage", isDirectory: true)
    }

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public func get(_ key: String, scriptId: String) throws -> String? {
        try load(scriptId: scriptId)[key]
    }

    public func set(_ key: String, value: String, scriptId: String) throws {
        var values = try load(scriptId: scriptId)
        values[key] = value
        try save(values, scriptId: scriptId)
    }

    public func remove(_ key: String, scriptId: String) throws {
        var values = try load(scriptId: scriptId)
        values.removeValue(forKey: key)
        try save(values, scriptId: scriptId)
    }

    public func removeAll(scriptId: String) throws {
        let url = fileURL(scriptId: scriptId)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func load(scriptId: String) throws -> [String: String] {
        let url = fileURL(scriptId: scriptId)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([String: String].self, from: data)
    }

    private func save(_ values: [String: String], scriptId: String) throws {
        try FileManager.default.createDirectory(at: storageURL, withIntermediateDirectories: true)
        let data = try JSONEncoder.toola.encode(values)
        try data.write(to: fileURL(scriptId: scriptId), options: .atomic)
    }

    private func fileURL(scriptId: String) -> URL {
        storageURL.appendingPathComponent("\(scriptId).json")
    }
}
