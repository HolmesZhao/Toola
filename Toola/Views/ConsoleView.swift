import SwiftUI

struct ConsoleView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            if let result = model.latestResult {
                NavigationLink {
                    RunResultView(result: result)
                } label: {
                    Label(result.success ? "Success" : "Failed", systemImage: result.success ? "checkmark.circle" : "xmark.octagon")
                        .accessibilityIdentifier("toola-last-run-status")
                }

                Section("Logs") {
                    ForEach(result.logs) { log in
                        LogRow(log: log)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "terminal")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No Runs Yet")
                        .font(.headline)
                    Text("Run a script to see logs here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            }
        }
        .navigationTitle("Console")
        .toolbar {
            if model.latestResult != nil {
                Button {
                    model.clearLatestResult()
                } label: {
                    Label("Clear Result", systemImage: "xmark.circle")
                }
            }
        }
    }
}
