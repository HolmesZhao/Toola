import XCTest
@testable import ToolaCore

final class PermissionManagerTests: XCTestCase {
    func testDefaultDecisionPromptsUntilAllowedOrDenied() {
        let manager = PermissionManager(store: InMemoryPermissionStore())
        let script = Script(
            manifest: ScriptManifest(id: "script-1", name: "Clip", permissions: [.clipboard]),
            code: ""
        )

        XCTAssertEqual(manager.decision(for: script.id, permission: .clipboard), .prompt)
        XCTAssertFalse(manager.isAllowed(script: script, permission: .clipboard))

        manager.setDecision(.allowed, scriptId: script.id, permission: .clipboard)
        XCTAssertEqual(manager.decision(for: script.id, permission: .clipboard), .allowed)
        XCTAssertTrue(manager.isAllowed(script: script, permission: .clipboard))

        manager.setDecision(.denied, scriptId: script.id, permission: .clipboard)
        XCTAssertFalse(manager.isAllowed(script: script, permission: .clipboard))
    }

    func testPermissionNotDeclaredIsDenied() {
        let manager = PermissionManager(store: InMemoryPermissionStore())
        let script = Script(manifest: ScriptManifest(id: "script-1", name: "No Network"), code: "")

        XCTAssertFalse(manager.isAllowed(script: script, permission: .network))
    }
}
