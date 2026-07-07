import SwiftUI

struct ScriptMetadataView: View {
    @Binding var script: Script
    @Binding var tagText: String

    var body: some View {
        Form {
            Section("Script") {
                TextField("Name", text: $script.manifest.name)
                    .accessibilityIdentifier("toola-script-name-field")
                TextField("Description", text: $script.manifest.description, axis: .vertical)
                    .accessibilityIdentifier("toola-script-description-field")
                TextField("Tags", text: $tagText)
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("toola-script-tags-field")
                Toggle("Favorite", isOn: $script.manifest.favorite)
                    .accessibilityIdentifier("toola-script-favorite-toggle")
            }
        }
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}
