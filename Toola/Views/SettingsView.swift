import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("editorFontSize") private var editorFontSize = 17.0

    var body: some View {
        List {
            Section("App") {
                LabeledContent("Name", value: "Toola")
                LabeledContent("Scripts", value: "\(model.scripts.count)")
                NavigationLink {
                    DocumentationView()
                } label: {
                    Label("Documentation", systemImage: "book")
                }
                .accessibilityIdentifier("toola-documentation-button")
            }

            Section("Editor") {
                HStack {
                    Text("Font Size")
                    Spacer()
                    Text("\(Int(editorFontSize)) pt")
                        .foregroundStyle(.secondary)
                }
                Slider(value: $editorFontSize, in: 13...24, step: 1)
                    .accessibilityIdentifier("toola-editor-font-size-slider")
            }

            Section("Web Server") {
                if let address = model.webServerAddress {
                    Text(address)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = address
                        model.showToast("Server address copied")
                    } label: {
                        Label("Copy Server Address", systemImage: "doc.on.doc")
                    }
                } else {
                    Text("Start a local server to edit scripts from another device on the same network.")
                        .foregroundStyle(.secondary)
                }

                Button {
                    model.toggleWebServer()
                } label: {
                    Label(
                        model.isWebServerRunning ? "Stop Server" : (model.isWebServerStarting ? "Starting..." : "Start Server"),
                        systemImage: model.isWebServerRunning ? "stop.circle" : "network"
                    )
                }
                .disabled(model.isWebServerStarting)
                .accessibilityIdentifier("toola-web-server-toggle-button")
            }

            Section("Storage") {
                Text(model.documentsPath)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = model.documentsPath
                    model.showToast("Path copied")
                } label: {
                    Label("Copy Storage Path", systemImage: "doc.on.doc")
                }
                .accessibilityIdentifier("toola-copy-storage-path-button")
            }

            Section("Diagnostics") {
                Button {
                    model.exportLatestShortcutRunResult()
                } label: {
                    Label("Export Latest Shortcut Result", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("toola-export-latest-shortcut-result-button")
            }

            if let message = model.lastErrorMessage {
                Section("Last Error") {
                    Text(message)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Settings")
    }
}
