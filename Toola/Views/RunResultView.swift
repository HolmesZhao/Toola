import SwiftUI

struct RunResultView: View {
    @EnvironmentObject private var model: AppModel

    let result: RunResult

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    Label(result.success ? "Success" : "Failed", systemImage: result.success ? "checkmark.circle" : "xmark.octagon")
                        .foregroundStyle(result.success ? .green : .red)
                        .accessibilityIdentifier("toola-run-result-status")
                }
                LabeledContent("Duration", value: String(format: "%.3fs", result.duration))
                LabeledContent("Script ID", value: result.scriptId)
            }

            Section("Logs") {
                if result.logs.isEmpty {
                    Text("No logs")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(result.logs) { log in
                        LogRow(log: log)
                    }
                }
            }
        }
        .navigationTitle("Run Result")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                model.exportRunResult(result)
            } label: {
                Label("Export Result", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("toola-export-run-result-button")
        }
    }
}

struct LogRow: View {
    let log: LogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(log.level.rawValue.uppercased(), systemImage: icon(for: log.level))
                .font(.caption.weight(.semibold))
                .foregroundStyle(color(for: log.level))
            Text(log.message)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
    }

    private func icon(for level: LogLevel) -> String {
        switch level {
        case .info: "info.circle"
        case .warning: "exclamationmark.triangle"
        case .error: "xmark.octagon"
        case .network: "network"
        case .permission: "lock"
        }
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .info: .primary
        case .warning: .orange
        case .error: .red
        case .network: .blue
        case .permission: .purple
        }
    }
}
