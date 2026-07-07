import SwiftUI
import UIKit

@main
struct ToolaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(Self.forcedColorScheme)
                .task {
                    model.bootstrap()
                }
                .alert("Toola", isPresented: $model.isShowingAlert) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.alertMessage)
                }
                .sheet(item: $model.exportFile) { file in
                    ActivityView(activityItems: [file.url])
                }
                .sheet(item: $model.previewImage) { preview in
                    ImagePreviewView(preview: preview)
                }
                .overlay(alignment: .center) {
                    if let toast = model.toastMessage {
                        Text(toast)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.black.opacity(0.82), in: Capsule())
                            .transition(.scale.combined(with: .opacity))
                    }
                }
        }
    }

    private static var forcedColorScheme: ColorScheme? {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-UITestForceDark") {
            return .dark
        }
        if arguments.contains("-UITestForceLight") {
            return .light
        }
        return nil
    }
}

private struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct ImagePreviewView: View {
    let preview: PendingPreviewImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let image = UIImage(data: preview.data) {
                    GeometryReader { proxy in
                        ScrollView([.horizontal, .vertical]) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                                .accessibilityIdentifier("toola-preview-image")
                        }
                        .background(Color(uiColor: .systemBackground))
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "photo")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("Preview unavailable")
                            .font(.headline)
                        Text("The image data could not be decoded.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                    .background(Color(uiColor: .systemBackground))
                }
            }
            .navigationTitle("Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Done", systemImage: "xmark")
                    }
                }
            }
        }
    }
}

private struct RootView: View {
    var body: some View {
        TabView {
            ScriptListView()
            .tabItem {
                Label("Scripts", systemImage: "scroll")
            }

            NavigationStack {
                ConsoleView()
            }
            .tabItem {
                Label("Console", systemImage: "terminal")
            }

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
    }
}
