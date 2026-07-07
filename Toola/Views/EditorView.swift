import SwiftUI

struct EditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("editorFontSize") private var editorFontSize = 17.0

    @State private var draft: Script
    @State private var savedDraft: Script
    @State private var tagText: String
    @State private var syntaxDiagnostic: SyntaxDiagnostic?
    @State private var isShowingSavePrompt = false
    @State private var isLandscape = false
    @State private var isShowingLandscapeMenu = false
    @State private var commandMenuOffset = CGSize.zero
    @State private var commandMenuBaseOffset = CGSize.zero

    init(script: Script) {
        _draft = State(initialValue: script)
        _savedDraft = State(initialValue: script)
        _tagText = State(initialValue: script.manifest.tags.joined(separator: ", "))
        _syntaxDiagnostic = State(initialValue: ScriptRuntime().validateSyntax(script.code))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                editorContent

                if isLandscape {
                    landscapeCommandMenu
                        .padding(.top, 12)
                        .padding(.leading, 12)
                }
            }
            .onAppear {
                updateLayout(size: proxy.size)
            }
            .onChange(of: proxy.size) { size in
                updateLayout(size: size)
            }
        }
        .navigationTitle(draft.manifest.name.isEmpty ? "Script" : draft.manifest.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(isLandscape ? .hidden : .visible, for: .navigationBar)
        .toolbar(isLandscape ? .hidden : .visible, for: .tabBar)
        .toolbar {
            if !isLandscape {
                ToolbarItem(placement: .topBarLeading) {
                    backButton
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    detailsLink
                    permissionsLink
                    resultLink
                    runButton
                }
            }
        }
        .alert("Save Changes?", isPresented: $isShowingSavePrompt) {
            Button("Save") {
                save()
                dismiss()
            }
            Button("Discard", role: .destructive) {
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save changes before leaving this script?")
        }
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            if !isLandscape {
                editorHeader
            }

            CodeEditorView(text: $draft.code, fontSize: editorFontSize)
                .accessibilityIdentifier("toola-code-editor")
                .onChange(of: draft.code) { newValue in
                    syntaxDiagnostic = model.validateSyntax(newValue)
                }

            if !isLandscape {
                syntaxBar
            }
        }
    }

    private var backButton: some View {
        Button {
            leaveEditor()
        } label: {
            Label("Toola", systemImage: "chevron.left")
        }
        .accessibilityIdentifier("toola-editor-back-button")
    }

    private var detailsLink: some View {
        NavigationLink {
            ScriptMetadataView(script: $draft, tagText: $tagText)
        } label: {
            Label("Details", systemImage: "slider.horizontal.3")
        }
        .accessibilityIdentifier("toola-editor-details-button")
    }

    private var permissionsLink: some View {
        NavigationLink {
            ScriptPermissionsView(script: $draft)
        } label: {
            Label("Permissions", systemImage: "lock")
        }
        .accessibilityIdentifier("toola-editor-permissions-button")
    }

    @ViewBuilder
    private var resultLink: some View {
        if let result = model.latestResult, result.scriptId == draft.id {
            NavigationLink {
                RunResultView(result: result)
            } label: {
                Label("Result", systemImage: result.success ? "checkmark.circle" : "xmark.octagon")
            }
            .accessibilityIdentifier("toola-editor-result-button")
        }
    }

    private var runButton: some View {
        Button {
            let script = save()
            model.runScript(script)
            isShowingLandscapeMenu = false
        } label: {
            Label(model.isRunning(draft) ? "Running" : "Run", systemImage: "play.fill")
        }
        .disabled(model.isRunning(draft) || syntaxDiagnostic != nil)
        .accessibilityIdentifier("toola-run-script-button")
    }

    private var landscapeCommandMenu: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) {
                    isShowingLandscapeMenu.toggle()
                }
            } label: {
                Label(draft.manifest.name.isEmpty ? "Script" : draft.manifest.name, systemImage: "ellipsis.curlybraces")
                    .lineLimit(1)
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 240, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(.black.opacity(0.78), in: Capsule())
            .accessibilityIdentifier("toola-landscape-command-menu-button")

            if isShowingLandscapeMenu {
                VStack(alignment: .leading, spacing: 4) {
                    landscapeBackButton
                    landscapeDetailsLink
                    landscapePermissionsLink
                    landscapeResultLink
                    landscapeRunButton
                }
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .shadow(radius: 12, y: 4)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
            }
        }
        .offset(commandMenuOffset)
        .highPriorityGesture(
            DragGesture()
                .onChanged { value in
                    commandMenuOffset = CGSize(
                        width: commandMenuBaseOffset.width + value.translation.width,
                        height: commandMenuBaseOffset.height + value.translation.height
                    )
                }
                .onEnded { _ in
                    commandMenuBaseOffset = commandMenuOffset
                }
        )
    }

    private var landscapeBackButton: some View {
        Button {
            isShowingLandscapeMenu = false
            leaveEditor()
        } label: {
            Label("Back", systemImage: "chevron.left")
        }
        .accessibilityIdentifier("toola-landscape-back-button")
    }

    private var landscapeDetailsLink: some View {
        NavigationLink {
            ScriptMetadataView(script: $draft, tagText: $tagText)
        } label: {
            Label("Details", systemImage: "slider.horizontal.3")
        }
        .accessibilityIdentifier("toola-landscape-details-button")
    }

    private var landscapePermissionsLink: some View {
        NavigationLink {
            ScriptPermissionsView(script: $draft)
        } label: {
            Label("Permissions", systemImage: "lock")
        }
        .accessibilityIdentifier("toola-landscape-permissions-button")
    }

    @ViewBuilder
    private var landscapeResultLink: some View {
        if let result = model.latestResult, result.scriptId == draft.id {
            NavigationLink {
                RunResultView(result: result)
            } label: {
                Label("Result", systemImage: result.success ? "checkmark.circle" : "xmark.octagon")
            }
            .accessibilityIdentifier("toola-landscape-result-button")
        }
    }

    private var landscapeRunButton: some View {
        Button {
            let script = save()
            model.runScript(script)
            isShowingLandscapeMenu = false
        } label: {
            Label(model.isRunning(draft) ? "Running" : "Run", systemImage: "play.fill")
        }
        .disabled(model.isRunning(draft) || syntaxDiagnostic != nil)
        .accessibilityIdentifier("toola-landscape-run-button")
    }

    private var editorHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: model.isRunning(draft) ? "hourglass" : "curlybraces")
                .foregroundStyle(model.isRunning(draft) ? Color.secondary : Color.blue)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(draft.manifest.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var syntaxBar: some View {
        HStack(spacing: 8) {
            Image(systemName: syntaxDiagnostic == nil ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(syntaxDiagnostic == nil ? .green : .orange)

            Text(syntaxDiagnostic?.message ?? "Syntax OK")
                .font(.caption)
                .foregroundStyle(syntaxDiagnostic == nil ? .secondary : .primary)
                .lineLimit(2)

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
        .accessibilityIdentifier("toola-syntax-status")
    }

    private var statusText: String {
        if model.isRunning(draft) {
            return "Running"
        }
        if let result = model.latestResult, result.scriptId == draft.id {
            return result.success ? "Last run succeeded" : "Last run failed"
        }
        return "\(draft.code.split(separator: "\n", omittingEmptySubsequences: false).count) lines"
    }

    private var hasUnsavedChanges: Bool {
        normalizedDraft != savedDraft
    }

    private var normalizedDraft: Script {
        var script = draft
        script.manifest.tags = normalizedTags
        return script
    }

    private var normalizedTags: [String] {
        tagText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func leaveEditor() {
        if hasUnsavedChanges {
            isShowingSavePrompt = true
        } else {
            dismiss()
        }
    }

    private func updateLayout(size: CGSize) {
        let landscape = size.width > size.height
        if isLandscape != landscape {
            isLandscape = landscape
            isShowingLandscapeMenu = false
        }
    }

    @discardableResult
    private func save() -> Script {
        let script = normalizedDraft
        draft = script
        savedDraft = script
        tagText = script.manifest.tags.joined(separator: ", ")
        model.saveScript(script)
        return script
    }
}
