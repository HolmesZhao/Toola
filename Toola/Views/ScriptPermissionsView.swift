import SwiftUI

struct ScriptPermissionsView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var script: Script

    var body: some View {
        List {
            Section("Declared Permissions") {
                ForEach(Permission.allCases) { permission in
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(permission.title, isOn: binding(for: permission))

                        if script.manifest.permissions.contains(permission) {
                            HStack {
                                Text(model.decision(script: script, permission: permission).rawValue.capitalized)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Allow \(permission.title)") {
                                    model.setPermission(.allowed, script: script, permission: permission)
                                }
                                .buttonStyle(.bordered)
                                Button("Deny") {
                                    model.setPermission(.denied, script: script, permission: permission)
                                }
                                .buttonStyle(.bordered)
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Permissions")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(for permission: Permission) -> Binding<Bool> {
        Binding {
            script.manifest.permissions.contains(permission)
        } set: { isEnabled in
            if isEnabled {
                if !script.manifest.permissions.contains(permission) {
                    script.manifest.permissions.append(permission)
                }
            } else {
                script.manifest.permissions.removeAll { $0 == permission }
                model.setPermission(.prompt, script: script, permission: permission)
            }
        }
    }
}
