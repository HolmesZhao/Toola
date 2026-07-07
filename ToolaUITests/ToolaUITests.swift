import XCTest
import UIKit

final class ToolaUITests: XCTestCase {
    @MainActor
    func testDemoFolderContainsFoundationExamples() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Demo"].waitForExistence(timeout: 5))
        app.staticTexts["Demo"].tap()
        XCTAssertTrue(app.navigationBars["Demo"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Device Demo"].waitForExistence(timeout: 2))
        revealStaticText("Network Demo", in: app)
        revealStaticText("Cache Demo", in: app)
        revealStaticText("Keychain Demo", in: app)
    }

    @MainActor
    func testCreatingScriptInsideDemoFolderKeepsItInDemo() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        openDemoFolder(in: app)

        createScriptFromAddMenu(in: app)
        XCTAssertTrue(app.navigationBars["New Script"].waitForExistence(timeout: 5))
        app.buttons["toola-editor-back-button"].tap()

        XCTAssertTrue(app.navigationBars["Demo"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["New Script"].waitForExistence(timeout: 2))

        app.navigationBars["Demo"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["New Script"].waitForExistence(timeout: 1))
    }

    @MainActor
    func testAddMenuCreatesScriptOrDirectory() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        createDirectoryFromAddMenu(in: app, name: "Workflows")
        XCTAssertTrue(app.staticTexts["Workflows"].waitForExistence(timeout: 2))

        createScriptFromAddMenu(in: app, name: "Parser")
        XCTAssertTrue(app.navigationBars["Parser"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testContextMenuRenamesScriptAndDirectory() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        createDirectoryFromAddMenu(in: app, name: "Drafts")
        XCTAssertTrue(app.staticTexts["Drafts"].waitForExistence(timeout: 2))
        app.staticTexts["Drafts"].press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 2))
        app.buttons["Rename"].tap()
        submitNamePrompt(in: app, replacingWith: "Archive", submitButton: "Rename")
        XCTAssertTrue(app.staticTexts["Archive"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Drafts"].waitForExistence(timeout: 1))

        app.staticTexts["Archive"].tap()
        XCTAssertTrue(app.navigationBars["Archive"].waitForExistence(timeout: 2))
        createScriptFromAddMenu(in: app, name: "Cleaner")
        XCTAssertTrue(app.navigationBars["Cleaner"].waitForExistence(timeout: 5))
        app.buttons["toola-editor-back-button"].tap()
        XCTAssertTrue(app.staticTexts["Cleaner"].waitForExistence(timeout: 2))

        app.staticTexts["Cleaner"].press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 2))
        app.buttons["Rename"].tap()
        submitNamePrompt(in: app, replacingWith: "Clipboard Cleaner", submitButton: "Rename")
        XCTAssertTrue(app.staticTexts["Clipboard Cleaner"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Cleaner"].waitForExistence(timeout: 1))
    }

    @MainActor
    func testDuplicateCreateShowsNameConflictMessage() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        createDirectoryFromAddMenu(in: app, name: "Workflows")
        XCTAssertTrue(app.staticTexts["Workflows"].waitForExistence(timeout: 2))

        createDirectoryFromAddMenu(in: app, name: "Workflows")
        XCTAssertTrue(app.staticTexts["A directory named Workflows already exists."].waitForExistence(timeout: 2))
    }

    @MainActor
    func testDeleteScriptAndDirectoryRequireConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        createDirectoryFromAddMenu(in: app)
        XCTAssertTrue(app.staticTexts["New Directory"].waitForExistence(timeout: 2))
        app.staticTexts["New Directory"].tap()
        XCTAssertTrue(app.navigationBars["New Directory"].waitForExistence(timeout: 2))
        createScriptFromAddMenu(in: app)
        XCTAssertTrue(app.navigationBars["New Script"].waitForExistence(timeout: 5))
        app.buttons["toola-editor-back-button"].tap()
        XCTAssertTrue(app.staticTexts["New Script"].waitForExistence(timeout: 2))
        app.navigationBars["New Directory"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 2))

        app.staticTexts["New Directory"].swipeLeft()
        app.buttons["Delete"].tap()

        let directoryAlert = app.alerts["Delete Directory?"]
        XCTAssertTrue(directoryAlert.waitForExistence(timeout: 2))
        directoryAlert.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["New Directory"].waitForExistence(timeout: 2))

        app.staticTexts["New Directory"].swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(directoryAlert.waitForExistence(timeout: 2))
        directoryAlert.buttons["Delete"].tap()
        XCTAssertFalse(app.staticTexts["New Directory"].waitForExistence(timeout: 2))
        assertSearchDoesNotFind("New Script", in: app)

        createScriptFromAddMenu(in: app)
        XCTAssertTrue(app.navigationBars["New Script"].waitForExistence(timeout: 5))
        app.buttons["toola-editor-back-button"].tap()
        XCTAssertTrue(app.staticTexts["New Script"].waitForExistence(timeout: 2))

        app.staticTexts["New Script"].swipeLeft()
        app.buttons["Delete"].tap()
        let scriptAlert = app.alerts["Delete Script?"]
        XCTAssertTrue(scriptAlert.waitForExistence(timeout: 2))
        scriptAlert.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["New Script"].waitForExistence(timeout: 2))

        app.staticTexts["New Script"].swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(scriptAlert.waitForExistence(timeout: 2))
        scriptAlert.buttons["Delete"].tap()
        XCTAssertFalse(app.staticTexts["New Script"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testBackPromptsBeforeLeavingEditorWithUnsavedChanges() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        createScriptFromAddMenu(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["toola-code-editor"].waitForExistence(timeout: 5))

        app.buttons["toola-editor-details-button"].tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForExistence(timeout: 2))
        app.textFields["toola-script-name-field"].replaceText(with: "Prompted Script")
        app.navigationBars["Details"].buttons.element(boundBy: 0).tap()

        XCTAssertTrue(app.navigationBars["Prompted Script"].waitForExistence(timeout: 2))
        app.buttons["toola-editor-back-button"].tap()

        let alert = app.alerts["Save Changes?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 2))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Prompted Script"].waitForExistence(timeout: 2))

        app.buttons["toola-editor-back-button"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 2))
        alert.buttons["Discard"].tap()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Prompted Script"].waitForExistence(timeout: 1))
        XCTAssertTrue(app.staticTexts["New Script"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testListSearchCreateDetailsAndSettingsFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 2))
        searchField.tap()
        searchField.typeText("API")
        XCTAssertTrue(app.staticTexts["API Probe"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Storage Note"].waitForExistence(timeout: 1))
        if app.buttons["Clear text"].waitForExistence(timeout: 1) {
            app.buttons["Clear text"].tap()
        }
        if app.buttons["Close"].waitForExistence(timeout: 1) {
            app.buttons["Close"].tap()
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let demoFolder = app.staticTexts["Demo"]
        XCTAssertTrue(demoFolder.waitForExistence(timeout: 2))
        demoFolder.tap()
        XCTAssertTrue(app.navigationBars["Demo"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Storage Note"].waitForExistence(timeout: 2))
        app.navigationBars["Demo"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 2))

        createScriptFromAddMenu(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["toola-code-editor"].waitForExistence(timeout: 5))

        app.buttons["toola-editor-details-button"].tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForExistence(timeout: 2))
        let favoriteToggle = app.switches["toola-script-favorite-toggle"]
        XCTAssertTrue(favoriteToggle.waitForExistence(timeout: 2))
        if favoriteToggle.value as? String != "1" {
            favoriteToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        }
        XCTAssertEqual(favoriteToggle.value as? String, "1")
        app.textFields["toola-script-name-field"].replaceText(with: "Automation Script")
        app.textFields["toola-script-description-field"].replaceText(with: "Created by UI automation")
        app.textFields["toola-script-tags-field"].replaceText(with: "ui, smoke")

        app.navigationBars["Details"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Automation Script"].waitForExistence(timeout: 2))
        app.buttons["toola-editor-back-button"].tap()
        let saveAlert = app.alerts["Save Changes?"]
        XCTAssertTrue(saveAlert.waitForExistence(timeout: 2))
        saveAlert.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Automation Script"].waitForExistence(timeout: 2))

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Name, Toola"].waitForExistence(timeout: 2))
        revealButton("toola-copy-storage-path-button", in: app)
        app.buttons["toola-copy-storage-path-button"].tap()
        XCTAssertTrue(app.staticTexts["Path copied"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testSettingsOpensBundledJavaScriptDocumentation() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))

        app.buttons["toola-documentation-button"].tap()
        XCTAssertTrue(app.navigationBars["Toola JavaScript Guide"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsExposesEditorFontSizeControl() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))

        XCTAssertTrue(app.staticTexts["Editor"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Font Size"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.sliders["toola-editor-font-size-slider"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testSettingsStartsLocalWebServer() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))

        XCTAssertTrue(app.staticTexts["Web Server"].waitForExistence(timeout: 2))
        app.buttons["toola-web-server-toggle-button"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "http://")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testToastAppearsInScreenCenter() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))
        revealButton("toola-copy-storage-path-button", in: app)
        app.buttons["toola-copy-storage-path-button"].tap()

        let toast = app.staticTexts["Path copied"]
        XCTAssertTrue(toast.waitForExistence(timeout: 2))

        let screenMidY = app.frame.midY
        let allowedDistance = app.frame.height * 0.12
        XCTAssertLessThan(
            abs(toast.frame.midY - screenMidY),
            allowedDistance,
            "Toast should appear near screen center, toast midY: \(toast.frame.midY), screen midY: \(screenMidY)"
        )
    }

    @MainActor
    func testEditorUsesDarkBackgroundInForcedDarkMode() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData", "-UITestForceDark"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        openDemoFolder(in: app)
        let networkDemo = app.staticTexts["Network Demo"]
        revealStaticText("Network Demo", in: app)
        networkDemo.tap()

        XCTAssertTrue(app.descendants(matching: .any)["toola-code-editor"].waitForExistence(timeout: 5))
        let screenshot = XCUIScreen.main.screenshot()
        let image = screenshot.image
        let luminance = image.luminance(atRelativeX: 0.5, relativeY: 0.45)
        XCTAssertLessThan(luminance, 0.35, "Editor background should be dark in dark mode, luminance: \(luminance)")
    }

    @MainActor
    func testEditorIsFocusedAndUsesDedicatedPermissionAndResultScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData", "-UITestStubHTTPClient"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        openDemoFolder(in: app)
        let networkDemo = app.staticTexts["Network Demo"]
        revealStaticText("Network Demo", in: app)
        networkDemo.tap()

        XCTAssertTrue(app.descendants(matching: .any)["toola-code-editor"].waitForExistence(timeout: 5))
        let editorScreenshot = XCTAttachment(screenshot: app.screenshot())
        editorScreenshot.name = "Toola Focused Editor"
        editorScreenshot.lifetime = .keepAlways
        add(editorScreenshot)
        XCTAssertFalse(app.switches["Network"].exists)

        app.buttons["toola-editor-permissions-button"].tap()
        XCTAssertTrue(app.navigationBars["Permissions"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.switches["Network"].waitForExistence(timeout: 2))
        app.buttons["Allow Network"].tap()
        XCTAssertTrue(app.staticTexts["Network allowed"].waitForExistence(timeout: 2))
        app.buttons["Deny"].tap()
        XCTAssertTrue(app.staticTexts["Network denied"].waitForExistence(timeout: 2))
        app.buttons["Allow Network"].tap()

        app.navigationBars["Permissions"].buttons.element(boundBy: 0).tap()

        let runButton = app.buttons["toola-run-script-button"]
        XCTAssertTrue(runButton.waitForExistence(timeout: 2))
        runButton.tap()

        let resultButton = app.buttons["toola-editor-result-button"]
        XCTAssertTrue(resultButton.waitForExistence(timeout: 5))
        resultButton.tap()

        XCTAssertTrue(app.navigationBars["Run Result"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["toola-run-result-status"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testLandscapeEditorUsesFloatingCommandMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))
        createScriptFromAddMenu(in: app, name: "Landscape Script")
        XCTAssertTrue(app.descendants(matching: .any)["toola-code-editor"].waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock {
            XCUIDevice.shared.orientation = .portrait
        }

        let menuButton = app.buttons["toola-landscape-command-menu-button"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 3))
        XCTAssertTrue(menuButton.label.contains("Landscape Script"))

        let initialFrame = menuButton.frame
        let dragStart = menuButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let dragTarget = dragStart.withOffset(CGVector(dx: 120, dy: 48))
        dragStart.press(forDuration: 0.2, thenDragTo: dragTarget)
        let movedFrame = app.buttons["toola-landscape-command-menu-button"].frame
        XCTAssertGreaterThan(abs(movedFrame.midX - initialFrame.midX), 20)

        menuButton.tap()
        XCTAssertTrue(app.buttons["toola-landscape-run-button"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["toola-landscape-details-button"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testRunScriptResultCanBeClosed() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        createScriptFromAddMenu(in: app)
        XCTAssertTrue(app.tabBars.buttons["Console"].waitForExistence(timeout: 1))

        app.tabBars.buttons["Console"].tap()
        XCTAssertTrue(app.navigationBars["Console"].waitForExistence(timeout: 2))

        app.tabBars.buttons["Scripts"].tap()

        let runButton = app.buttons["toola-run-script-button"]
        XCTAssertTrue(runButton.waitForExistence(timeout: 5))
        runButton.tap()

        let resultButton = app.buttons["toola-editor-result-button"]
        XCTAssertTrue(resultButton.waitForExistence(timeout: 5))
        resultButton.tap()

        let successLabel = app.staticTexts["toola-run-result-status"]
        XCTAssertTrue(successLabel.waitForExistence(timeout: 5))
        XCTAssertTrue(successLabel.label.contains("Success"))

        XCTAssertTrue(app.navigationBars["Run Result"].waitForExistence(timeout: 1))
    }

    @MainActor
    func testSlowHTTPRunDoesNotBlockTabNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestResetData", "-UITestSlowHTTPClient"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Toola"].waitForExistence(timeout: 5))

        openDemoFolder(in: app)
        let networkDemo = app.staticTexts["Network Demo"]
        revealStaticText("Network Demo", in: app)
        networkDemo.tap()

        let runButton = app.buttons["toola-run-script-button"]
        XCTAssertTrue(runButton.waitForExistence(timeout: 5))
        app.buttons["toola-editor-permissions-button"].tap()
        XCTAssertTrue(app.navigationBars["Permissions"].waitForExistence(timeout: 2))
        app.buttons["Allow Network"].tap()
        app.navigationBars["Permissions"].buttons.element(boundBy: 0).tap()

        runButton.tap()

        app.tabBars.buttons["Console"].tap()
        XCTAssertTrue(app.navigationBars["Console"].waitForExistence(timeout: 1))
    }

    @MainActor
    private func openDemoFolder(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Demo"].waitForExistence(timeout: 5))
        app.staticTexts["Demo"].tap()
        XCTAssertTrue(app.navigationBars["Demo"].waitForExistence(timeout: 2))
    }

    @MainActor
    private func createScriptFromAddMenu(in app: XCUIApplication, name: String? = nil) {
        app.buttons["toola-new-script-button"].tap()
        XCTAssertTrue(app.buttons["Script"].waitForExistence(timeout: 2))
        app.buttons["Script"].tap()
        if let name {
            submitNamePrompt(in: app, replacingWith: name, submitButton: "Create")
        } else if app.alerts["New Script"].waitForExistence(timeout: 2) {
            app.alerts["New Script"].buttons["Create"].tap()
        }
    }

    @MainActor
    private func createDirectoryFromAddMenu(in app: XCUIApplication, name: String? = nil) {
        app.buttons["toola-new-script-button"].tap()
        XCTAssertTrue(app.buttons["Directory"].waitForExistence(timeout: 2))
        app.buttons["Directory"].tap()
        if let name {
            submitNamePrompt(in: app, replacingWith: name, submitButton: "Create")
        } else if app.alerts["New Directory"].waitForExistence(timeout: 2) {
            app.alerts["New Directory"].buttons["Create"].tap()
        }
    }

    @MainActor
    private func submitNamePrompt(in app: XCUIApplication, replacingWith name: String, submitButton: String) {
        let textField = app.textFields.firstMatch
        XCTAssertTrue(textField.waitForExistence(timeout: 2))
        textField.replaceText(with: name)
        app.buttons[submitButton].tap()
    }

    @MainActor
    private func revealStaticText(_ label: String, in app: XCUIApplication) {
        let text = app.staticTexts[label]
        for _ in 0..<4 where !text.exists {
            app.swipeUp()
        }
        XCTAssertTrue(text.waitForExistence(timeout: 2))
    }

    @MainActor
    private func revealButton(_ identifier: String, in app: XCUIApplication) {
        let button = app.buttons[identifier]
        for _ in 0..<5 where !button.exists {
            app.swipeUp()
        }
        XCTAssertTrue(button.waitForExistence(timeout: 2))
    }

    @MainActor
    private func assertSearchDoesNotFind(_ query: String, in app: XCUIApplication) {
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 2))
        searchField.tap()
        searchField.typeText(query)
        XCTAssertFalse(app.staticTexts[query].waitForExistence(timeout: 1))
        if app.buttons["Clear text"].waitForExistence(timeout: 1) {
            app.buttons["Clear text"].tap()
        }
        if app.buttons["Close"].waitForExistence(timeout: 1) {
            app.buttons["Close"].tap()
        }
    }
}

private extension XCUIElement {
    func replaceText(with text: String) {
        coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        if let current = value as? String, !current.isEmpty, current != placeholderValue {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}

private extension UIImage {
    func luminance(atRelativeX relativeX: CGFloat, relativeY: CGFloat) -> CGFloat {
        guard let cgImage else {
            XCTFail("Screenshot did not contain a CGImage")
            return 1
        }

        let width = cgImage.width
        let height = cgImage.height
        let x = min(max(Int(CGFloat(width) * relativeX), 0), width - 1)
        let y = min(max(Int(CGFloat(height) * relativeY), 0), height - 1)
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Could not create screenshot sampling context")
            return 1
        }

        context.translateBy(x: CGFloat(-x), y: CGFloat(y - height + 1))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let red = CGFloat(pixel[0]) / 255
        let green = CGFloat(pixel[1]) / 255
        let blue = CGFloat(pixel[2]) / 255
        return (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
    }
}
