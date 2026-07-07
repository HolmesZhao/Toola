import XCTest
@testable import ToolaCore

final class ToolaStorageTests: XCTestCase {
    private var rootURL: URL!
    private var storage: ToolaStorage!

    override func setUpWithError() throws {
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolaStorageTests-\(UUID().uuidString)", isDirectory: true)
        storage = ToolaStorage(rootURL: rootURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootURL)
    }

    func testSetGetRemoveIsScopedByScript() throws {
        try storage.set("token", value: "abc", scriptId: "script-a")
        try storage.set("token", value: "xyz", scriptId: "script-b")

        XCTAssertEqual(try storage.get("token", scriptId: "script-a"), "abc")
        XCTAssertEqual(try storage.get("token", scriptId: "script-b"), "xyz")

        try storage.remove("token", scriptId: "script-a")

        XCTAssertNil(try storage.get("token", scriptId: "script-a"))
        XCTAssertEqual(try storage.get("token", scriptId: "script-b"), "xyz")
    }
}
