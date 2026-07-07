import Foundation

public protocol PermissionStore: AnyObject {
    func decision(scriptId: String, permission: Permission) -> PermissionDecision?
    func setDecision(_ decision: PermissionDecision, scriptId: String, permission: Permission)
    func reset(scriptId: String)
}

public final class InMemoryPermissionStore: PermissionStore {
    private var decisions: [String: PermissionDecision] = [:]

    public init() {}

    public func decision(scriptId: String, permission: Permission) -> PermissionDecision? {
        decisions[key(scriptId: scriptId, permission: permission)]
    }

    public func setDecision(_ decision: PermissionDecision, scriptId: String, permission: Permission) {
        decisions[key(scriptId: scriptId, permission: permission)] = decision
    }

    public func reset(scriptId: String) {
        decisions = decisions.filter { !$0.key.hasPrefix("\(scriptId)::") }
    }

    private func key(scriptId: String, permission: Permission) -> String {
        "\(scriptId)::\(permission.rawValue)"
    }
}

public final class UserDefaultsPermissionStore: PermissionStore {
    private let defaults: UserDefaults
    private let namespace = "toola.permission"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func decision(scriptId: String, permission: Permission) -> PermissionDecision? {
        defaults.string(forKey: key(scriptId: scriptId, permission: permission))
            .flatMap(PermissionDecision.init(rawValue:))
    }

    public func setDecision(_ decision: PermissionDecision, scriptId: String, permission: Permission) {
        defaults.set(decision.rawValue, forKey: key(scriptId: scriptId, permission: permission))
    }

    public func reset(scriptId: String) {
        for (key, _) in defaults.dictionaryRepresentation() where key.hasPrefix("\(namespace).\(scriptId).") {
            defaults.removeObject(forKey: key)
        }
    }

    private func key(scriptId: String, permission: Permission) -> String {
        "\(namespace).\(scriptId).\(permission.rawValue)"
    }
}

public final class PermissionManager {
    private let store: PermissionStore

    public init(store: PermissionStore) {
        self.store = store
    }

    public func decision(for scriptId: String, permission: Permission) -> PermissionDecision {
        store.decision(scriptId: scriptId, permission: permission) ?? .prompt
    }

    public func setDecision(_ decision: PermissionDecision, scriptId: String, permission: Permission) {
        store.setDecision(decision, scriptId: scriptId, permission: permission)
    }

    public func isAllowed(script: Script, permission: Permission) -> Bool {
        guard script.manifest.permissions.contains(permission) else { return false }
        return decision(for: script.id, permission: permission) == .allowed
    }

    public func reset(scriptId: String) {
        store.reset(scriptId: scriptId)
    }
}
