import XCTest

final class GuideDocumentationTests: XCTestCase {
    func testJavaScriptGuideHasMobileLayoutRules() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains(#"@media (max-width: 640px)"#))
        XCTAssertTrue(html.contains(#"overflow-x: auto;"#))
        XCTAssertTrue(html.contains(#"overflow-wrap: anywhere;"#))
        XCTAssertTrue(html.contains(##"<a href="#foundation-reference">Foundation Reference</a>"##))
    }

    func testJavaScriptGuideCodeBlocksStayWithinDocumentBounds() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains(#"section {"#))
        XCTAssertTrue(html.contains(#"overflow: hidden;"#))
        XCTAssertTrue(html.contains(#"min-width: 0;"#))
        XCTAssertTrue(html.contains(#"pre {"#))
        XCTAssertTrue(html.contains(#"width: 100%;"#))
        XCTAssertTrue(html.contains(#"max-width: 100%;"#))
        XCTAssertTrue(html.contains(#"pre code {"#))
        XCTAssertTrue(html.contains(#"display: block;"#))
        XCTAssertTrue(html.contains(#"width: max-content;"#))
        XCTAssertTrue(html.contains(#"min-width: 100%;"#))
    }

    func testJavaScriptGuideOmitsFoundationAPIQuickMapButKeepsReference() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertFalse(html.contains(##"<a href="#foundation">Foundation APIs</a>"##))
        XCTAssertFalse(html.contains(##"<section id="foundation">"##))
        XCTAssertFalse(html.contains("Foundation APIs"))
        XCTAssertTrue(html.contains(##"<a href="#foundation-reference">Foundation Reference</a>"##))
        XCTAssertTrue(html.contains(##"<section id="foundation-reference">"##))
        XCTAssertTrue(html.contains(##"<a href="#wda-reference">WDA Reference</a>"##))
        XCTAssertTrue(html.contains(##"<a href="#demos">Demo Walkthrough</a>"##))
        XCTAssertTrue(html.contains(##"<a href="#webserver">Web Server</a>"##))
    }

    func testJavaScriptGuideDocumentsFoundationAPIsIndividually() throws {
        let html = try javaScriptGuideHTML()
        let requiredEntries = [
            "console.log(...)",
            "$ui.alert(message)",
            "$ui.toast(message)",
            "$shortcut.input / $input",
            "$result",
            "$device.info",
            "$device.space",
            "$device.taptic(level)",
            "$app.tips(message)",
            "$app.listen(handlers)",
            "$app.notify(event)",
            "$app.openURL(url)",
            "$app.preview(imageBase64)",
            "$system.call(number)",
            "$system.exportToFiles(options)",
            "$clipboard.text",
            "$clipboard.links / $clipboard.link",
            "$clipboard.set(options)",
            "$clipboard.copy(options)",
            "$clipboard.clear()",
            "$storage.get(key)",
            "$storage.set(key, value)",
            "$cache.set(key, value)",
            "$cache.setAsync(options)",
            "$keychain.set(key, value, domain)",
            "$keychain.keys(domain)",
            "$thread.background(options)",
            "$thread.main(options)",
            "$delay(seconds, handler)",
            "$wait(seconds)",
            "$timer.schedule(options)",
            "$http.get(options)",
            "$http.post(options)",
            "$http.download(options)",
            "$network.proxy_settings"
        ]

        for entry in requiredEntries {
            XCTAssertTrue(html.contains("<h3>\(entry)</h3>"), "Missing guide entry for \(entry)")
        }
    }

    func testJavaScriptGuideDocumentsAdvancedWDAHelpers() throws {
        let html = try javaScriptGuideHTML()
        let requiredEntries = [
            "$wda.probe(options)",
            "$wda.snapshot(options)",
            "$wda.screenshot(options)",
            "$wda.drag(options)",
            "$wda.swipe(options)",
            "element.doubleTap()",
            "element.touchAndHold(options)",
            "element.value()",
            "element.scroll(options)",
            "element.drag(options)",
            "element.swipe(options)",
            "$wda.waitUntilExistsName(value, waitOptions)",
            "$wda.waitUntilExistsId(value, waitOptions)",
            "$wda.waitUntilExistsXPath(value, waitOptions)"
        ]

        for entry in requiredEntries {
            XCTAssertTrue(html.contains("<h3>\(entry)</h3>"), "Missing guide entry for \(entry)")
        }
        XCTAssertTrue(html.contains("excludedAttributes"))
        XCTAssertTrue(html.contains("excluded_attributes"))
        XCTAssertFalse(html.contains("<h3>$wda.windowSize()</h3>"))
    }

    func testJavaScriptGuideDocumentsWaitUntilExistsLocatorSupport() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains("Locator names support the same values as <code>$wda.find</code>"))
        XCTAssertTrue(html.contains("Only <code>name</code>, <code>id</code>, and <code>xpath</code> have dedicated wait helpers."))
    }

    func testJavaScriptGuideDocumentsWDAInputFrequency() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains(#"$wda.input({ value: "hello", frequency: 3 })"#))
        XCTAssertTrue(html.contains(#"field.type({ value: "hello", frequency: 2 })"#))
        XCTAssertTrue(html.contains("frequency"))
    }

    func testJavaScriptGuideDocumentsWDARequestTimeouts() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains("requestTimeout"))
        XCTAssertTrue(html.contains(#"$wda.findName("极速打卡成功", { timeout: 2000 })"#))
        XCTAssertTrue(html.contains("For wait calls, <code>timeout</code> is the overall wait; use <code>requestTimeout</code>"))
        XCTAssertTrue(html.contains("request timeout 会限制每一次 HTTP 请求的等待时间"))
    }

    func testJavaScriptGuideDocumentsShortcutSystemTimeouts() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains("Shortcuts waits for the whole <code>Run Toola Script</code> action"))
        XCTAssertTrue(html.contains("keep synchronous Shortcut runs under about 20-25 seconds"))
        XCTAssertTrue(html.contains("快捷指令会等待整个 <code>Run Toola Script</code> action"))
        XCTAssertTrue(html.contains("同步运行尽量控制在 20-25 秒以内"))
    }

    func testJavaScriptGuideSupportsChineseLanguageToggle() throws {
        let html = try javaScriptGuideHTML()

        XCTAssertTrue(html.contains(#"data-language-toggle"#))
        XCTAssertTrue(html.contains("简体中文"))
        XCTAssertTrue(html.contains("快速开始"))
        XCTAssertTrue(html.contains("Foundation 参考"))
        XCTAssertTrue(html.contains("$wda 所有调用都是同步的"))
        XCTAssertTrue(html.contains("每个脚本都是一个名为"))
    }

    private func javaScriptGuideHTML() throws -> String {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Toola/ToolaJavaScriptGuide.html")
        return try String(contentsOf: url, encoding: .utf8)
    }
}
