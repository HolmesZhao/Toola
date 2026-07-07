import SwiftUI

struct ScriptListView: View {
    @EnvironmentObject private var model: AppModel
    @State private var path: [ScriptListRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScriptListContent(folderPath: nil, path: $path)
            .navigationDestination(for: ScriptListRoute.self) { route in
                switch route {
                case .folder(let folderPath):
                    ScriptListContent(folderPath: folderPath, path: $path)
                case .script(let scriptId):
                    if let script = model.scripts.first(where: { $0.id == scriptId }) {
                        EditorView(script: script)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("Script Missing")
                                .font(.headline)
                            Text("This script no longer exists.")
                                .foregroundStyle(.secondary)
                            Button {
                                path.removeAll { $0 == .script(scriptId) }
                            } label: {
                                Label("Back", systemImage: "chevron.left")
                            }
                        }
                        .padding()
                    }
                }
            }
        }
    }
}

private enum ScriptListRoute: Hashable {
    case folder(String)
    case script(String)
}

private struct ScriptListContent: View {
    @EnvironmentObject private var model: AppModel
    let folderPath: String?
    @Binding var path: [ScriptListRoute]
    @State private var isShowingCreateOptions = false
    @State private var pendingDeletion: PendingDeletion?
    @State private var namePrompt: NamePrompt?
    @State private var namePromptText = ""

    private var isRoot: Bool {
        folderPath == nil
    }

    private var folders: [ScriptFolderSummary] {
        isRoot && !model.isFilteringScripts ? model.rootFolders : []
    }

    private var scripts: [Script] {
        model.visibleScripts(in: folderPath)
    }

    private var hasContent: Bool {
        !folders.isEmpty || !scripts.isEmpty
    }

    var body: some View {
        contentList
        .navigationTitle(folderPath ?? "Toola")
        .searchable(text: $model.query, prompt: "Search scripts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingCreateOptions = true
                } label: {
                    Label("New Script", systemImage: "plus")
                }
                .accessibilityIdentifier("toola-new-script-button")
            }
        }
        .confirmationDialog("Create", isPresented: $isShowingCreateOptions, titleVisibility: .visible) {
            Button("Script") {
                showNamePrompt(.createScript(folderPath: folderPath ?? ""), defaultName: "New Script")
            }
            if isRoot {
                Button("Directory") {
                    showNamePrompt(.createDirectory, defaultName: "New Directory")
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(namePromptTitle, isPresented: isShowingNamePrompt) {
            TextField("Name", text: $namePromptText)
            Button("Cancel", role: .cancel) {}
            Button(namePromptSubmitTitle) {
                submitNamePrompt()
            }
        } message: {
            Text(namePromptMessage)
        }
        .alert(deleteAlertTitle, isPresented: isShowingDeleteAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                confirmDelete()
            }
        } message: {
            Text(deleteAlertMessage)
        }
    }

    private var isShowingNamePrompt: Binding<Bool> {
        Binding {
            namePrompt != nil
        } set: { isPresented in
            if !isPresented {
                namePrompt = nil
                namePromptText = ""
            }
        }
    }

    private var namePromptTitle: String {
        switch namePrompt {
        case .createScript: "New Script"
        case .createDirectory: "New Directory"
        case .renameScript: "Rename Script"
        case .renameDirectory: "Rename Directory"
        case nil: "Name"
        }
    }

    private var namePromptSubmitTitle: String {
        switch namePrompt {
        case .renameScript, .renameDirectory: "Rename"
        default: "Create"
        }
    }

    private var namePromptMessage: String {
        switch namePrompt {
        case .createScript: "Enter a script name."
        case .createDirectory: "Enter a directory name."
        case .renameScript: "Enter a new script name."
        case .renameDirectory: "Enter a new directory name."
        case nil: ""
        }
    }

    private func showNamePrompt(_ prompt: NamePrompt, defaultName: String) {
        namePromptText = defaultName
        namePrompt = prompt
    }

    private func submitNamePrompt() {
        let trimmed = namePromptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        switch namePrompt {
        case .createScript(let folderPath):
            if let script = model.createScript(name: trimmed, folderPath: folderPath) {
                path.append(.script(script.id))
            }
        case .createDirectory:
            _ = model.createDirectory(name: trimmed)
        case .renameScript(let script):
            model.renameScript(script, name: trimmed)
        case .renameDirectory(let folder):
            model.renameDirectory(path: folder.path, name: trimmed)
            path.removeAll { $0 == .folder(folder.path) }
        case nil:
            break
        }
        namePrompt = nil
        namePromptText = ""
    }

    private var isShowingDeleteAlert: Binding<Bool> {
        Binding {
            pendingDeletion != nil
        } set: { isPresented in
            if !isPresented {
                pendingDeletion = nil
            }
        }
    }

    private var deleteAlertTitle: String {
        switch pendingDeletion {
        case .script: "Delete Script?"
        case .folder: "Delete Directory?"
        case nil: "Delete?"
        }
    }

    private var deleteAlertMessage: String {
        switch pendingDeletion {
        case .script(let script):
            "Delete \(script.manifest.name)? This cannot be undone."
        case .folder(let folder):
            "Delete \(folder.name) and all scripts inside it? This cannot be undone."
        case nil:
            "This cannot be undone."
        }
    }

    private func confirmDelete() {
        switch pendingDeletion {
        case .script(let script):
            model.deleteScript(script)
            path.removeAll { $0 == .script(script.id) }
        case .folder(let folder):
            model.deleteDirectory(path: folder.path)
            path.removeAll { $0 == .folder(folder.path) }
        case nil:
            break
        }
        pendingDeletion = nil
    }

    private var contentList: some View {
        List {
            if !hasContent {
                EmptyScriptsView(isSearching: model.isFilteringScripts)
            } else {
                ForEach(folders) { folder in
                    folderRow(folder)
                }

                ForEach(scripts) { script in
                    scriptRow(script)
                }
            }
        }
    }

    private func folderRow(_ folder: ScriptFolderSummary) -> some View {
        NavigationLink(value: ScriptListRoute.folder(folder.path)) {
            FolderRow(folder: folder)
        }
        .contextMenu {
            Button {
                showNamePrompt(.renameDirectory(folder), defaultName: folder.name)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                pendingDeletion = .folder(folder)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func scriptRow(_ script: Script) -> some View {
        NavigationLink(value: ScriptListRoute.script(script.id)) {
            ScriptRow(script: script, showsFolderContext: isRoot && model.isFilteringScripts)
        }
        .contextMenu {
            Button {
                showNamePrompt(.renameScript(script), defaultName: script.manifest.name)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                model.toggleFavorite(script)
            } label: {
                Label(script.manifest.favorite ? "Unfavorite" : "Favorite", systemImage: "star")
            }
            .tint(.yellow)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                pendingDeletion = .script(script)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                if let duplicate = model.duplicateScript(script) {
                    path.append(.script(duplicate.id))
                }
            } label: {
                Label("Duplicate", systemImage: "doc.on.doc")
            }
            .tint(.indigo)
        }
    }
}

private enum PendingDeletion {
    case script(Script)
    case folder(ScriptFolderSummary)
}

private enum NamePrompt {
    case createScript(folderPath: String)
    case createDirectory
    case renameScript(Script)
    case renameDirectory(ScriptFolderSummary)
}

private struct EmptyScriptsView: View {
    let isSearching: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: isSearching ? "magnifyingglass" : "scroll")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(isSearching ? "No Matches" : "No Scripts")
                .font(.headline)
            Text(isSearching ? "Try a different search." : "Create a script to start automating.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct FolderRow: View {
    let folder: ScriptFolderSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.teal)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(folder.name)
                    .font(.headline)
                Text("\(folder.count) scripts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct ScriptRow: View {
    let script: Script
    var showsFolderContext = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: script.manifest.favorite ? "star.fill" : "curlybraces")
                .foregroundStyle(script.manifest.favorite ? .yellow : .blue)
                .frame(width: 28, height: 28)
                .accessibilityIdentifier(script.manifest.favorite ? "toola-script-favorite-icon" : "toola-script-icon")

            VStack(alignment: .leading, spacing: 4) {
                Text(script.manifest.name)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        if showsFolderContext, !script.manifest.folderPath.isEmpty {
            return script.manifest.folderPath
        }
        if !script.manifest.description.isEmpty {
            return script.manifest.description
        }
        if !script.manifest.tags.isEmpty {
            return script.manifest.tags.joined(separator: ", ")
        }
        return script.manifest.permissions.map(\.title).joined(separator: ", ")
    }
}
