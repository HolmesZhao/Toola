# Toola Foundation and Folders Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a JSBox Foundation-compatible runtime subset and two-level script folders with Demo scripts.

**Architecture:** Keep the JavaScript API in `ToolaCore` and expose it through focused bridge services that are injected into `ScriptRuntimeEnvironment`. Keep script folder membership as `ScriptManifest.folderPath` metadata so existing on-disk script directories do not need to move. Update SwiftUI list navigation to show folder rows at the root and script rows inside folders.

**Tech Stack:** Swift, SwiftUI, JavaScriptCore, XCTest, Build iOS Apps plugin `test_sim`.

## Global Constraints

- Do not expose `$device.isJailbroken`.
- Do not expose `$app.autoKeyboardEnabled`.
- Do not expose `$app.keyboardToolbarEnabled`.
- Do not expose `$prefs`.
- Do not expose `$l10n` or `$app.strings`.
- Do not expose `$system.makeIcon`.
- Network only supports `$http.get`, `$http.post`, `$http.download`, and `$network.proxy_settings`.
- UI supports exactly one folder level for this milestone.
- Demo scripts live inside a `Demo` folder.
- Editor focused layout, unsaved-change prompt, dedicated Permissions page, and dedicated Run Result page must remain.
- Verification must include `swift test` and Build iOS Apps plugin full `test_sim`.

---

## File Structure

- Modify `Sources/ToolaCore/Models.swift`: add `Permission.keychain`, add `ScriptManifest.folderPath`.
- Modify `Sources/ToolaCore/ScriptStore.swift`: persist/load folder metadata, seed Demo scripts, create folder-scoped scripts.
- Create `Sources/ToolaCore/FoundationServices.swift`: value stores and protocol boundaries for cache, keychain, device, app, system, network download, clipboard helpers, and schedulers.
- Modify `Sources/ToolaCore/ScriptRuntime.swift`: inject Foundation globals and convert JS values to Swift JSON strings.
- Modify `Sources/ToolaCore/ToolaStorage.swift`: extend storage to support JSON-compatible cache values and namespace helpers.
- Modify `Toola/AppModel.swift`: wire Foundation services, folder-scoped create/search behavior, export-to-Files callbacks.
- Modify `Toola/Views/ScriptListView.swift`: root folder rows and folder detail navigation.
- Modify `Toola/Views/ScriptPermissionsView.swift`: show `Keychain` permission.
- Modify `ToolaUITests/ToolaUITests.swift`: folder/Demo UI automation coverage.
- Modify existing `Tests/ToolaCoreTests/*.swift`: runtime, store, cache, keychain, clipboard, thread tests.

---

### Task 1: Script Folders in Core Store

**Files:**
- Modify: `Sources/ToolaCore/Models.swift`
- Modify: `Sources/ToolaCore/ScriptStore.swift`
- Modify: `Tests/ToolaCoreTests/ModelsTests.swift`
- Modify: `Tests/ToolaCoreTests/ScriptStoreTests.swift`

**Interfaces:**
- Produces: `ScriptManifest.folderPath: String`
- Produces: `ScriptStore.createScript(name:template:permissions:folderPath:) throws -> Script`
- Produces: `Script.folderName` computed behavior through `manifest.folderPath`

- [ ] **Step 1: Write failing model/store tests**

Add tests that encode/decode `folderPath`, create a script in `Demo`, reload it, and assert the seeded templates are all in `Demo`.

Run: `swift test --filter ScriptStoreTests`

Expected: FAIL because `folderPath` and folder-aware create APIs do not exist.

- [ ] **Step 2: Add model field**

Add `folderPath: String = ""` to `ScriptManifest`, include it in the initializer, and rely on Swift Codable defaults by adding a custom `init(from:)` that defaults missing legacy manifests to `""`.

- [ ] **Step 3: Add folder-aware store create and seed**

Update `createScript` signature:

```swift
public func createScript(
    name: String,
    template: String = ScriptTemplates.blank.code,
    permissions: [Permission] = [],
    folderPath: String = ""
) throws -> Script
```

Set `manifest.folderPath = folderPath`. Update `seedTemplatesIfNeeded()` so every demo template is created with `folderPath: "Demo"`.

- [ ] **Step 4: Run core tests**

Run: `swift test --filter ScriptStoreTests && swift test --filter ModelsTests`

Expected: PASS.

---

### Task 2: Foundation Service Boundaries

**Files:**
- Create: `Sources/ToolaCore/FoundationServices.swift`
- Modify: `Sources/ToolaCore/Models.swift`
- Modify: `Sources/ToolaCore/ScriptRuntime.swift`
- Modify: `Tests/ToolaCoreTests/ScriptRuntimeTests.swift`

**Interfaces:**
- Produces: `ToolaCacheStore`
- Produces: `ToolaKeychainStore`
- Produces: `ToolaDeviceInfoProvider`
- Produces: `ToolaSystemActions`
- Produces: `ToolaScheduler`
- Produces: `Permission.keychain`

- [ ] **Step 1: Write failing runtime surface test**

Add a test script that logs:

```js
console.log(typeof $device.info)
console.log(typeof $app.info)
console.log(typeof $system.exportToFiles)
console.log(typeof $cache.set)
console.log(typeof $keychain.set)
console.log(typeof $thread.main)
console.log(typeof $delay)
console.log(typeof $wait)
console.log(typeof $timer.schedule)
console.log(typeof $clipboard.clear)
console.log(typeof $prefs)
console.log(typeof $l10n)
console.log(typeof $system.makeIcon)
console.log(typeof $device.isJailbroken)
```

Assert included APIs are not `undefined` and excluded APIs are `undefined`.

Run: `swift test --filter ScriptRuntimeTests/testRuntimeExposesFoundationSubset`

Expected: FAIL.

- [ ] **Step 2: Add service protocols**

Create focused protocols and in-memory defaults:

```swift
public protocol ToolaCacheStore: Sendable { ... }
public protocol ToolaKeychainStore: Sendable { ... }
public protocol ToolaDeviceInfoProvider: Sendable { ... }
public protocol ToolaSystemActions: Sendable { ... }
public protocol ToolaScheduler: Sendable { ... }
```

Keep implementations simple and testable.

- [ ] **Step 3: Add environment dependencies**

Extend `ScriptRuntimeEnvironment` with cache, keychain, device, system, and scheduler dependencies using default in-memory/no-op implementations for tests.

- [ ] **Step 4: Add bootstrap globals**

Inject `$device`, `$app`, `$system`, `$network`, `$cache`, `$keychain`, `$thread`, `$delay`, `$wait`, `$timer`, and expanded `$clipboard` with only the supported API names.

- [ ] **Step 5: Run surface test**

Run: `swift test --filter ScriptRuntimeTests/testRuntimeExposesFoundationSubset`

Expected: PASS.

---

### Task 3: Cache and Keychain Behavior

**Files:**
- Modify: `Sources/ToolaCore/FoundationServices.swift`
- Modify: `Sources/ToolaCore/ScriptRuntime.swift`
- Modify: `Tests/ToolaCoreTests/ScriptRuntimeTests.swift`
- Create or modify: `Tests/ToolaCoreTests/FoundationServicesTests.swift`

**Interfaces:**
- Produces: `$cache.set/get/remove/clear` and Async variants
- Produces: `$keychain.set/get/remove/clear/keys`

- [ ] **Step 1: Write failing cache tests**

Test script:

```js
$cache.set("sample", { a: [1, 2], b: "ok" })
console.log(JSON.stringify($cache.get("sample")))
$cache.remove("sample")
console.log($cache.get("sample") === null)
$cache.set("x", 1)
$cache.clear()
console.log($cache.get("x") === null)
```

Assert logs contain `{"a":[1,2],"b":"ok"}`, `true`, `true`.

- [ ] **Step 2: Write failing keychain tests**

Test script:

```js
console.log($keychain.set("token", "abc", "demo"))
console.log($keychain.get("token", "demo"))
console.log(JSON.stringify($keychain.keys("demo")))
console.log($keychain.remove("token", "demo"))
console.log($keychain.clear("demo"))
```

Assert keychain permission is required and domain namespace works.

- [ ] **Step 3: Implement JSON value serialization**

Use `JSValue.toObject()` plus `JSONSerialization` for cache values. Store values by script id and key.

- [ ] **Step 4: Implement keychain store**

For core tests, use an in-memory keychain store. In app wiring, use a Security framework-backed store when available.

- [ ] **Step 5: Run tests**

Run: `swift test --filter ScriptRuntimeTests`

Expected: PASS.

---

### Task 4: Network, System Export, Clipboard, and Device/App APIs

**Files:**
- Modify: `Sources/ToolaCore/FoundationServices.swift`
- Modify: `Sources/ToolaCore/ScriptRuntime.swift`
- Modify: `Toola/AppModel.swift`
- Modify: `Tests/ToolaCoreTests/ScriptRuntimeTests.swift`
- Modify: `ToolaUITests/ToolaUITests.swift`

**Interfaces:**
- Produces: `$http.get/post/download(optionsOrUrl)`
- Produces: `$network.proxy_settings`
- Produces: `$system.exportToFiles(options)`
- Produces: expanded `$clipboard`
- Produces: `$device` and `$app` supported fields

- [ ] **Step 1: Write failing network tests**

Cover string and object forms:

```js
console.log($http.get("https://example.com/a"))
$http.post({ url: "https://example.com/b", body: { ok: true }, handler: function(resp) {
  console.log(resp.data)
}})
$http.download({ url: "https://example.com/file", handler: function(resp) {
  console.log(resp.data.length > 0)
}})
console.log(typeof $network.proxy_settings)
console.log(typeof $http.request)
```

Assert `$http.request` is `undefined`.

- [ ] **Step 2: Write failing clipboard tests**

Set text with URLs/emails/phones/dates and assert helper properties parse expected values.

- [ ] **Step 3: Implement object-option HTTP bridge**

Support `url`, `header`, `body`, `timeout`, `proxy`, `handler`, and `progress`. For handler form, invoke callback with `{ data, rawData, response, error }`. For synchronous form, return `data`.

- [ ] **Step 4: Implement system export bridge**

Add a `ToolaSystemActions.exportToFiles(name:text:data:completion:)` callback. In app, write a temporary file and present system export UI. In core tests, use a fake system action and assert it was called.

- [ ] **Step 5: Implement clipboard helper parsing**

Use `NSDataDetector` for links, emails, phone numbers, and dates. Use base64 strings for image/data values.

- [ ] **Step 6: Run tests**

Run: `swift test --filter ScriptRuntimeTests`

Expected: PASS.

---

### Task 5: Thread Helpers

**Files:**
- Modify: `Sources/ToolaCore/FoundationServices.swift`
- Modify: `Sources/ToolaCore/ScriptRuntime.swift`
- Modify: `Tests/ToolaCoreTests/ScriptRuntimeTests.swift`

**Interfaces:**
- Produces: `$thread.background(optionsOrFunction)`
- Produces: `$thread.main(optionsOrFunction)`
- Produces: `$delay(seconds, handler)`
- Produces: `$wait(seconds)`
- Produces: `$timer.schedule(options)`

- [ ] **Step 1: Write failing scheduler tests**

Use short delays:

```js
$thread.main(function() { console.log("main") })
$thread.background({ delay: 0.01, handler: function() { console.log("background") }})
const task = $delay(0.01, function() { console.log("delay") })
const canceled = $delay(0.01, function() { console.log("nope") })
canceled.cancel()
const timer = $timer.schedule({ interval: 0.01, handler: function() {
  console.log("tick")
  timer.invalidate()
}})
```

Assert logs include `main`, `background`, `delay`, `tick`, and not `nope`.

- [ ] **Step 2: Implement scheduler**

Keep scheduled callbacks alive until the script runtime waits for outstanding tasks or a short deterministic drain interval. Return JavaScript objects with `cancel()` and `invalidate()`.

- [ ] **Step 3: Run scheduler tests**

Run: `swift test --filter ScriptRuntimeTests/testRuntimeThreadHelpers`

Expected: PASS.

---

### Task 6: Script List Folders, Demo Scripts, and UI Verification

**Files:**
- Modify: `Toola/AppModel.swift`
- Modify: `Toola/Views/ScriptListView.swift`
- Modify: `Sources/ToolaCore/ScriptStore.swift`
- Modify: `ToolaUITests/ToolaUITests.swift`

**Interfaces:**
- Produces: root list folder rows
- Produces: folder detail list
- Produces: New Script in current folder
- Produces: Demo folder seed scripts

- [ ] **Step 1: Write failing UI test for Demo folder**

Add `testDemoFolderContainsFoundationExamples`:

```swift
XCTAssertTrue(app.staticTexts["Demo"].waitForExistence(timeout: 5))
app.staticTexts["Demo"].tap()
XCTAssertTrue(app.navigationBars["Demo"].waitForExistence(timeout: 2))
XCTAssertTrue(app.staticTexts["Device Demo"].exists)
XCTAssertTrue(app.staticTexts["Network Demo"].exists)
XCTAssertTrue(app.staticTexts["Cache Demo"].exists)
XCTAssertTrue(app.staticTexts["Keychain Demo"].exists)
```

Run with Build iOS Apps plugin:

`test_sim` with `-only-testing:ToolaUITests/ToolaUITests/testDemoFolderContainsFoundationExamples`

Expected: FAIL.

- [ ] **Step 2: Add folder grouping to AppModel**

Add helpers:

```swift
var rootFolders: [ScriptFolderSummary]
func scripts(in folderPath: String) -> [Script]
func createScript(folderPath: String = "") -> Script?
```

- [ ] **Step 3: Update ScriptListView**

At root, show folder rows first. Folder row has folder icon, title, and count. Navigation destination accepts a folder path and renders the same list style scoped to that folder.

- [ ] **Step 4: Add demo scripts**

Seed `Device Demo`, `App Demo`, `System Export Demo`, `Network Demo`, `Cache Demo`, `Keychain Demo`, `Thread Demo`, and `Clipboard Demo` with correct permissions and runnable sample code.

- [ ] **Step 5: Update existing UI tests**

Existing tests that look for `API Probe` at root should first open `Demo` or use search if the test is intentionally root-level.

- [ ] **Step 6: Run full verification**

Run:

```bash
swift test
```

Then Build iOS Apps plugin:

```text
test_sim extraArgs=["CODE_SIGNING_ALLOWED=NO"]
```

Expected: all tests pass, 0 failures, 0 warnings.

- [ ] **Step 7: Capture plugin UI proof**

Use Build iOS Apps plugin `build_run_sim`, `snapshot_ui`, `touch`, and `screenshot` to show the root list, Demo folder, and one demo script editor.

---

## Self-Review

Spec coverage:

- Foundation included/excluded API scope: Tasks 2-5.
- Network narrowed to get/post/download/proxy_settings: Task 4.
- Cache all APIs: Task 3.
- Keychain all APIs: Task 3.
- Thread all APIs: Task 5.
- Clipboard all APIs: Task 4.
- System export to Files: Task 4.
- Two-level script folders and Demo folder: Tasks 1 and 6.
- UI automation and Build iOS Apps verification: Task 6.

Placeholder scan:

- The plan contains no unresolved markers.

Type consistency:

- `folderPath` is consistently stored on `ScriptManifest`.
- `Permission.keychain` is consistently used by runtime and permissions UI.
- Demo folder is consistently represented by the literal `Demo`.
