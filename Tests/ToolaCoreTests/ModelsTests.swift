import XCTest
@testable import ToolaCore

final class ModelsTests: XCTestCase {
    func testManifestRoundTripsWithPermissions() throws {
        let manifest = ScriptManifest(
            id: "script-1",
            name: "Clean Clipboard",
            description: "Trim clipboard text",
            permissions: [.clipboard, .ui],
            tags: ["text"],
            favorite: true,
            folderPath: "Demo"
        )

        let data = try JSONEncoder.toola.encode(manifest)
        let decoded = try JSONDecoder.toola.decode(ScriptManifest.self, from: data)

        XCTAssertEqual(decoded.id, "script-1")
        XCTAssertEqual(decoded.name, "Clean Clipboard")
        XCTAssertEqual(decoded.entry, "main.js")
        XCTAssertEqual(decoded.permissions, [.clipboard, .ui])
        XCTAssertEqual(decoded.tags, ["text"])
        XCTAssertTrue(decoded.favorite)
        XCTAssertEqual(decoded.folderPath, "Demo")
    }

    func testManifestDefaultsLegacyFolderPathToRoot() throws {
        let json = """
        {
          "id": "legacy-script",
          "name": "Legacy",
          "version": "1.0.0",
          "author": "Me",
          "description": "",
          "entry": "main.js",
          "createdAt": "2026-07-02T00:00:00Z",
          "updatedAt": "2026-07-02T00:00:00Z",
          "permissions": [],
          "tags": [],
          "favorite": false
        }
        """

        let decoded = try JSONDecoder.toola.decode(ScriptManifest.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.folderPath, "")
    }

    func testLogEntryKeepsLevelMessageAndTimestamp() {
        let date = Date(timeIntervalSince1970: 100)
        let log = LogEntry(
            id: "log-1",
            scriptId: "script-1",
            level: .error,
            message: "Boom",
            createdAt: date
        )

        XCTAssertEqual(log.level, .error)
        XCTAssertEqual(log.message, "Boom")
        XCTAssertEqual(log.createdAt, date)
    }

    func testRunResultBuildsReadableExportText() {
        let result = RunResult(
            scriptId: "wda-script",
            logs: [
                LogEntry(
                    id: "log-1",
                    scriptId: "wda-script",
                    level: .network,
                    message: "WDA $wda.open POST /session/1/wda/apps/activate finished",
                    createdAt: Date(timeIntervalSince1970: 1_704_067_202)
                ),
                LogEntry(
                    id: "log-2",
                    scriptId: "wda-script",
                    level: .error,
                    message: "Tap failed",
                    createdAt: Date(timeIntervalSince1970: 1_704_067_203)
                )
            ],
            startedAt: Date(timeIntervalSince1970: 1_704_067_200),
            endedAt: Date(timeIntervalSince1970: 1_704_067_204),
            success: false
        )

        XCTAssertEqual(
            result.exportText,
            """
            Toola Run Result
            Status: Failed
            Script ID: wda-script
            Started At: 2024-01-01T00:00:00Z
            Ended At: 2024-01-01T00:00:04Z
            Duration: 4.000s

            Logs:
            [2024-01-01T00:00:02Z] NETWORK WDA $wda.open POST /session/1/wda/apps/activate finished
            [2024-01-01T00:00:03Z] ERROR Tap failed
            """
        )
    }
}
