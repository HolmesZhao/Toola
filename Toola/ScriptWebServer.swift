import Foundation

struct ScriptWebServerResponse: Equatable {
    var statusCode: Int
    var contentType: String
    var body: String
}

struct WebDAVScriptLocation: Equatable {
    var folderPath: String
    var scriptName: String
}

final class WebDAVScriptMirror {
    let rootURL: URL
    private var scriptIDsByRelativePath: [String: String] = [:]
    private let fileManager: FileManager

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
    }

    func refresh(scripts: [Script], directories: [String]) throws {
        if fileManager.fileExists(atPath: rootURL.path) {
            try fileManager.removeItem(at: rootURL)
        }
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)

        scriptIDsByRelativePath = [:]
        for directory in directories {
            try fileManager.createDirectory(
                at: rootURL.appendingPathComponent(sanitizedPath(directory), isDirectory: true),
                withIntermediateDirectories: true
            )
        }

        var usedNamesByFolder: [String: Set<String>] = [:]
        for script in scripts.sorted(by: webDAVSort) {
            let folderPath = sanitizedPath(script.manifest.folderPath)
            let scriptName = uniqueFileName(
                sanitizedFileName(script.manifest.name),
                in: folderPath,
                usedNamesByFolder: &usedNamesByFolder
            )
            let scriptDirectory = rootURL
                .appendingPathComponent(folderPath, isDirectory: true)
                .appendingPathComponent(scriptName, isDirectory: true)
            try fileManager.createDirectory(at: scriptDirectory, withIntermediateDirectories: true)
            let fileURL = scriptDirectory.appendingPathComponent(script.manifest.entry, isDirectory: false)
            try script.code.write(to: fileURL, atomically: true, encoding: .utf8)
            scriptIDsByRelativePath[relativePath(for: fileURL)] = script.id
        }
    }

    @discardableResult
    func syncToStore(_ store: ScriptStore) throws -> Bool {
        var changed = false
        let files = try mainJavaScriptFiles()
        var scriptsByID = Dictionary(uniqueKeysWithValues: try store.loadScripts().map { ($0.id, $0) })
        var seenScriptIDs = Set<String>()

        for fileURL in files {
            let relativePath = relativePath(for: fileURL)
            guard let location = scriptLocation(relativePath: relativePath) else { continue }
            let code = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
            if !location.folderPath.isEmpty {
                try store.createDirectory(path: location.folderPath)
            }

            if let mappedID = scriptIDsByRelativePath[relativePath],
               var script = scriptsByID[mappedID] {
                let scriptChanged = script.manifest.name != location.scriptName
                    || script.manifest.folderPath != location.folderPath
                    || script.code != code
                script.manifest.name = location.scriptName
                script.manifest.folderPath = location.folderPath
                script.code = code
                if scriptChanged {
                    try store.saveScript(script)
                    changed = true
                }
                scriptsByID[script.id] = script
                seenScriptIDs.insert(script.id)
                continue
            }

            if var existing = scriptsByID.values.first(where: {
                $0.manifest.folderPath == location.folderPath
                    && $0.manifest.name.caseInsensitiveCompare(location.scriptName) == .orderedSame
            }) {
                if existing.code != code {
                    existing.code = code
                    try store.saveScript(existing)
                    changed = true
                }
                scriptsByID[existing.id] = existing
                scriptIDsByRelativePath[relativePath] = existing.id
                seenScriptIDs.insert(existing.id)
                continue
            }

            let created = try store.createScript(
                name: location.scriptName,
                template: code,
                folderPath: location.folderPath
            )
            scriptsByID[created.id] = created
            scriptIDsByRelativePath[relativePath] = created.id
            seenScriptIDs.insert(created.id)
            changed = true
        }

        for scriptID in Set(scriptIDsByRelativePath.values).subtracting(seenScriptIDs) {
            try store.deleteScript(id: scriptID)
            changed = true
        }
        return changed
    }

    func reassignMovedItem(from sourcePath: String, to destinationPath: String) {
        let sourceURL = URL(fileURLWithPath: sourcePath)
        let destinationURL = URL(fileURLWithPath: destinationPath)
        let sourceRelativePath = relativePath(for: sourceURL)
        let destinationRelativePath = relativePath(for: destinationURL)

        if let scriptID = scriptIDsByRelativePath.removeValue(forKey: sourceRelativePath) {
            scriptIDsByRelativePath[destinationRelativePath] = scriptID
            return
        }

        let sourcePrefix = sourceRelativePath.hasSuffix("/") ? sourceRelativePath : "\(sourceRelativePath)/"
        let destinationPrefix = destinationRelativePath.hasSuffix("/") ? destinationRelativePath : "\(destinationRelativePath)/"
        for (relativePath, scriptID) in scriptIDsByRelativePath where relativePath.hasPrefix(sourcePrefix) {
            scriptIDsByRelativePath.removeValue(forKey: relativePath)
            let suffix = String(relativePath.dropFirst(sourcePrefix.count))
            scriptIDsByRelativePath["\(destinationPrefix)\(suffix)"] = scriptID
        }
    }

    func scriptLocation(relativePath: String) -> WebDAVScriptLocation? {
        let parts = relativePath.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts.last == "main.js" else { return nil }
        let scriptName = parts[parts.count - 2]
        let folderPath = parts.dropLast(2).joined(separator: "/")
        return WebDAVScriptLocation(folderPath: folderPath, scriptName: scriptName)
    }

    func isScriptFile(path: String) -> Bool {
        scriptLocation(relativePath: relativePath(for: URL(fileURLWithPath: path))) != nil
    }

    private func mainJavaScriptFiles() throws -> [URL] {
        guard fileManager.fileExists(atPath: rootURL.path) else { return [] }
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return try enumerator.compactMap { item in
            guard let url = item as? URL, url.lastPathComponent == "main.js" else { return nil }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey])
            return values.isRegularFile == true ? url : nil
        }
        .sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    private func relativePath(for fileURL: URL) -> String {
        let rootPath = rootURL.standardizedFileURL.path
        let filePath = fileURL.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath) else { return fileURL.lastPathComponent }
        return String(filePath.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func webDAVSort(_ lhs: Script, _ rhs: Script) -> Bool {
        if lhs.manifest.folderPath != rhs.manifest.folderPath {
            return lhs.manifest.folderPath.localizedCaseInsensitiveCompare(rhs.manifest.folderPath) == .orderedAscending
        }
        return lhs.manifest.name.localizedCaseInsensitiveCompare(rhs.manifest.name) == .orderedAscending
    }

    private func sanitizedPath(_ path: String) -> String {
        path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { sanitizedFileName(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: "/")
    }

    private func sanitizedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:")
            .union(.newlines)
            .union(.controlCharacters)
        let cleaned = name
            .components(separatedBy: invalid)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled" : cleaned
    }

    private func uniqueFileName(
        _ preferredName: String,
        in folderPath: String,
        usedNamesByFolder: inout [String: Set<String>]
    ) -> String {
        var usedNames = usedNamesByFolder[folderPath, default: []]
        var candidate = preferredName
        var index = 2
        while usedNames.contains(candidate.lowercased()) {
            candidate = "\(preferredName) \(index)"
            index += 1
        }
        usedNames.insert(candidate.lowercased())
        usedNamesByFolder[folderPath] = usedNames
        return candidate
    }
}

final class LocalScriptWebServer: NSObject, GCDWebDAVServerDelegate {
    private let store: ScriptStore
    private let mirror: WebDAVScriptMirror
    private let onScriptsChanged: () -> Void
    private var server: GCDWebDAVServer?

    init(store: ScriptStore, mirrorRootURL: URL, onScriptsChanged: @escaping () -> Void) {
        self.store = store
        self.mirror = WebDAVScriptMirror(rootURL: mirrorRootURL)
        self.onScriptsChanged = onScriptsChanged
    }

    func refreshFromStore() throws {
        try mirror.refresh(scripts: store.loadScripts(), directories: store.loadDirectories())
    }

    func start(onReady: @escaping @Sendable (Result<UInt16, Error>) -> Void) throws {
        try refreshFromStore()

        let davServer = GCDWebDAVServer(uploadDirectory: mirror.rootURL.path)
        davServer.delegate = self
        installToolaCompatibilityHandlers(on: davServer)
        guard davServer.start(withPort: 0, bonjourName: nil) else {
            throw WebDAVServerError.startFailed
        }

        server = davServer
        let port = UInt16(davServer.port)
        onReady(.success(port))
    }

    func stop() {
        server?.stop()
        server = nil
    }

    func davServer(_ server: GCDWebDAVServer, didUploadFileAtPath path: String) {
        if mirror.isScriptFile(path: path) {
            syncChangedMirror()
        }
    }

    func davServer(_ server: GCDWebDAVServer, didMoveItemFromPath fromPath: String, toPath: String) {
        mirror.reassignMovedItem(from: fromPath, to: toPath)
        syncChangedMirror()
    }

    func davServer(_ server: GCDWebDAVServer, didCopyItemFromPath fromPath: String, toPath: String) {
        syncChangedMirror()
    }

    func davServer(_ server: GCDWebDAVServer, didDeleteItemAtPath path: String) {
        syncChangedMirror()
    }

    func davServer(_ server: GCDWebDAVServer, didCreateDirectoryAtPath path: String) {
        syncChangedMirror()
    }

    private func installToolaCompatibilityHandlers(on davServer: GCDWebDAVServer) {
        davServer.addHandler(
            match: { [weak self] method, url, headers, path, query in
                guard method == "GET",
                      let self,
                      let mirrorURL = self.mirrorURL(forRequestPath: path),
                      self.isDirectory(at: mirrorURL)
                else {
                    return nil
                }
                return GCDWebServerRequest(method: method, url: url, headers: headers, path: path, query: query)
            },
            processBlock: { [weak self] request in
                self?.directoryListingResponse(for: request.path) ?? GCDWebServerResponse(statusCode: 404)
            }
        )

        davServer.addHandler(
            match: { method, url, headers, path, query in
                guard method == "PUT",
                      LocalScriptWebServer.headerValue("Range", in: headers) != nil
                else {
                    return nil
                }
                return GCDWebServerFileRequest(method: method, url: url, headers: headers, path: path, query: query)
            },
            processBlock: { [weak self] request in
                guard let self, let fileRequest = request as? GCDWebServerFileRequest else {
                    return GCDWebServerResponse(statusCode: 500)
                }
                return self.replaceFileFromUpload(fileRequest)
            }
        )

        davServer.addHandler(
            match: { method, url, headers, path, query in
                guard method == "DELETE",
                      LocalScriptWebServer.headerValue("Depth", in: headers)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) == "0"
                else {
                    return nil
                }
                return GCDWebServerRequest(method: method, url: url, headers: headers, path: path, query: query)
            },
            processBlock: { [weak self] request in
                self?.deleteDepthZeroItem(at: request.path) ?? GCDWebServerResponse(statusCode: 404)
            }
        )

        davServer.addHandler(
            match: { method, url, headers, path, query in
                guard method == "MOVE",
                      let destination = LocalScriptWebServer.headerValue("Destination", in: headers),
                      let scheme = URL(string: destination)?.scheme?.lowercased(),
                      scheme == "webdav" || scheme == "webdavs"
                else {
                    return nil
                }
                return GCDWebServerRequest(method: method, url: url, headers: headers, path: path, query: query)
            },
            processBlock: { [weak self] request in
                self?.moveWebDAVSchemeItem(request) ?? GCDWebServerResponse(statusCode: 404)
            }
        )
    }

    private static func headerValue(_ name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    private func mirrorURL(forRequestPath path: String) -> URL? {
        let components = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        guard components.allSatisfy({ $0 != "." && $0 != ".." }) else { return nil }

        var url = mirror.rootURL
        for component in components {
            url.appendPathComponent(component)
        }

        let rootPath = mirror.rootURL.standardizedFileURL.path
        let candidatePath = url.standardizedFileURL.path
        guard candidatePath == rootPath || candidatePath.hasPrefix("\(rootPath)/") else {
            return nil
        }
        return url
    }

    private func isDirectory(at url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func directoryListingResponse(for path: String) -> GCDWebServerResponse {
        guard let directoryURL = mirrorURL(forRequestPath: path), isDirectory(at: directoryURL) else {
            return GCDWebServerResponse(statusCode: 404)
        }

        do {
            let itemURLs = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            let normalizedPath = path.hasSuffix("/") ? path : "\(path)/"
            var html = """
            <!doctype html><html><head><meta charset="utf-8"><title>Index of \(htmlEscaped(normalizedPath))</title><style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;margin:24px;}li{line-height:1.8;}</style></head><body><h1>Index of \(htmlEscaped(normalizedPath))</h1><ul>
            """
            for itemURL in itemURLs.sorted(by: { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }) {
                let values = try itemURL.resourceValues(forKeys: [.isDirectoryKey])
                let isDirectory = values.isDirectory == true
                let displayName = isDirectory ? "\(itemURL.lastPathComponent)/" : itemURL.lastPathComponent
                let href = displayName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? displayName
                html += #"<li><a href="\#(href)">\#(htmlEscaped(displayName))</a></li>"#
            }
            html += "</ul></body></html>"
            return GCDWebServerDataResponse(data: Data(html.utf8), contentType: "text/html; charset=utf-8")
        } catch {
            return GCDWebServerResponse(statusCode: 500)
        }
    }

    private func replaceFileFromUpload(_ request: GCDWebServerFileRequest) -> GCDWebServerResponse {
        guard let destinationURL = mirrorURL(forRequestPath: request.path) else {
            return GCDWebServerResponse(statusCode: 404)
        }

        let parentURL = destinationURL.deletingLastPathComponent()
        guard isDirectory(at: parentURL) else {
            return GCDWebServerResponse(statusCode: 409)
        }

        var isDirectory: ObjCBool = false
        let existed = FileManager.default.fileExists(atPath: destinationURL.path, isDirectory: &isDirectory)
        guard !isDirectory.boolValue else {
            return GCDWebServerResponse(statusCode: 405)
        }

        do {
            if existed {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(atPath: request.temporaryPath, toPath: destinationURL.path)
            notifyMirrorChanged()
            return GCDWebServerResponse(statusCode: existed ? 204 : 201)
        } catch {
            return GCDWebServerResponse(statusCode: 500)
        }
    }

    private func deleteDepthZeroItem(at path: String) -> GCDWebServerResponse {
        guard let itemURL = mirrorURL(forRequestPath: path) else {
            return GCDWebServerResponse(statusCode: 404)
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: itemURL.path, isDirectory: &isDirectory) else {
            return GCDWebServerResponse(statusCode: 404)
        }
        guard !isDirectory.boolValue else {
            return GCDWebServerResponse(statusCode: 400)
        }

        do {
            try FileManager.default.removeItem(at: itemURL)
            notifyMirrorChanged()
            return GCDWebServerResponse(statusCode: 204)
        } catch {
            return GCDWebServerResponse(statusCode: 500)
        }
    }

    private func moveWebDAVSchemeItem(_ request: GCDWebServerRequest) -> GCDWebServerResponse {
        guard let sourceURL = mirrorURL(forRequestPath: request.path),
              let destinationPath = destinationPath(for: request),
              let destinationURL = mirrorURL(forRequestPath: destinationPath)
        else {
            return GCDWebServerResponse(statusCode: 400)
        }

        let parentURL = destinationURL.deletingLastPathComponent()
        guard isDirectory(at: parentURL) else {
            return GCDWebServerResponse(statusCode: 409)
        }

        let overwrite = Self.headerValue("Overwrite", in: request.headers)
        let destinationExists = FileManager.default.fileExists(atPath: destinationURL.path)
        guard !destinationExists || overwrite == "T" else {
            return GCDWebServerResponse(statusCode: 412)
        }

        do {
            if destinationExists {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
            DispatchQueue.main.async { [weak self] in
                self?.mirror.reassignMovedItem(from: sourceURL.path, to: destinationURL.path)
                self?.syncChangedMirror()
            }
            return GCDWebServerResponse(statusCode: destinationExists ? 204 : 201)
        } catch {
            return GCDWebServerResponse(statusCode: 500)
        }
    }

    private func destinationPath(for request: GCDWebServerRequest) -> String? {
        guard let destination = Self.headerValue("Destination", in: request.headers),
              let host = Self.headerValue("Host", in: request.headers),
              let url = URL(string: destination),
              let scheme = url.scheme?.lowercased(),
              scheme == "webdav" || scheme == "webdavs"
        else {
            return nil
        }

        var destinationHost = url.host ?? ""
        if let port = url.port {
            destinationHost += ":\(port)"
        }
        guard destinationHost == host else { return nil }
        return url.path.removingPercentEncoding ?? url.path
    }

    private func notifyMirrorChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.syncChangedMirror()
        }
    }

    private func htmlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func syncChangedMirror() {
        do {
            let changed = try mirror.syncToStore(store)
            if changed {
                onScriptsChanged()
            }
        } catch {
            assertionFailure(error.localizedDescription)
        }
    }
}

extension LocalScriptWebServer: @unchecked Sendable {}

private enum WebDAVServerError: LocalizedError {
    case startFailed

    var errorDescription: String? {
        "Unable to start WebDAV server."
    }
}
