import XCTest

final class PrivacyManifestTests: XCTestCase {
    func testPrivacyManifestDeclaresRequiredReasonAPIs() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let manifestURL = root.appendingPathComponent("Toola/PrivacyInfo.xcprivacy")
        let data = try Data(contentsOf: manifestURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        )

        let declarations = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        var reasonsByType: [String: Set<String>] = [:]
        for declaration in declarations {
            guard
                let type = declaration["NSPrivacyAccessedAPIType"] as? String,
                let reasons = declaration["NSPrivacyAccessedAPITypeReasons"] as? [String]
            else {
                continue
            }
            reasonsByType[type] = Set(reasons)
        }

        XCTAssertEqual(reasonsByType["NSPrivacyAccessedAPICategoryUserDefaults"], ["CA92.1"])
        XCTAssertEqual(reasonsByType["NSPrivacyAccessedAPICategoryFileTimestamp"], ["C617.1"])
        XCTAssertEqual(reasonsByType["NSPrivacyAccessedAPICategoryDiskSpace"], ["85F4.1"])
    }

    func testPrivacyManifestIsBundledWithAppTarget() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let projectURL = root.appendingPathComponent("Toola.xcodeproj/project.pbxproj")
        let project = try String(contentsOf: projectURL, encoding: .utf8)

        XCTAssertTrue(project.contains("PrivacyInfo.xcprivacy in Resources"))
        XCTAssertTrue(project.contains("PrivacyInfo.xcprivacy"))
    }
}
