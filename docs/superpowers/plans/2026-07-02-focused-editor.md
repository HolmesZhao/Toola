# Focused Editor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rework Toola's script editor into a focused code-first screen with independent result and permission pages plus JavaScript syntax validation and highlighting.

**Architecture:** Introduce small dedicated SwiftUI views for code editing, metadata, permissions, and results. Add syntax validation to ToolaCore so UI and tests can share one parser path. Use Runestone through a wrapper so the rest of the app is not coupled to the editor library.

**Tech Stack:** SwiftUI, JavaScriptCore, Runestone, TreeSitterLanguages JavaScript Runestone support, XCTest, XCUITest.

## Global Constraints

- iOS deployment target remains 16.0.
- Existing `$ui`, `$http`, `$clipboard`, and `$storage` script APIs remain compatible.
- Syntax validation parses code without executing user code or Toola bridge calls.
- Result and permission details are not inline sections inside `EditorView`.
- If SwiftPM dependency resolution fails, keep the wrapper and fallback to `TextEditor` while preserving behavior.

---

### Task 1: Core Syntax Validation

**Files:**
- Modify: `Sources/ToolaCore/Models.swift`
- Modify: `Sources/ToolaCore/ScriptRuntime.swift`
- Modify: `Tests/ToolaCoreTests/ScriptRuntimeTests.swift`

**Interfaces:**
- Produces: `public struct SyntaxDiagnostic: Equatable, Sendable`
- Produces: `public func validateSyntax(_ code: String) -> SyntaxDiagnostic?`

- [x] Write failing tests for valid JavaScript, invalid JavaScript, and validation without HTTP side effects.
- [x] Run `swift test --filter ScriptRuntimeTests` and confirm the new tests fail because `validateSyntax` does not exist.
- [x] Add `SyntaxDiagnostic` and `ScriptRuntime.validateSyntax(_:)` using `new Function(code)` inside an isolated `JSContext`.
- [x] Run `swift test --filter ScriptRuntimeTests` and confirm the tests pass.

### Task 2: Editor Screen Split

**Files:**
- Modify: `Toola/AppModel.swift`
- Modify: `Toola/Views/EditorView.swift`
- Create: `Toola/Views/RunResultView.swift`
- Create: `Toola/Views/ScriptPermissionsView.swift`
- Create: `Toola/Views/ScriptMetadataView.swift`
- Modify: `Toola/Views/ConsoleView.swift`
- Modify: `ToolaUITests/ToolaUITests.swift`

**Interfaces:**
- Consumes: `ScriptRuntime.validateSyntax(_:)`
- Produces: `EditorView` with accessibility identifiers `toola-code-editor`, `toola-editor-permissions-button`, `toola-editor-result-button`, `toola-syntax-status`

- [x] Write UI tests proving the editor has a code editor, no inline permission toggles, navigates to Permissions, and navigates to Result after run.
- [x] Run the focused UI test and confirm it fails on the current form-based editor.
- [x] Move run logs to `RunResultView`.
- [x] Move permission toggles and decisions to `ScriptPermissionsView`.
- [x] Move name, description, and tags to `ScriptMetadataView`.
- [x] Rebuild `EditorView` around the large editor and compact toolbar.
- [x] Run the focused UI test and confirm it passes.

### Task 3: Runestone Code Editor

**Files:**
- Modify: `Toola.xcodeproj/project.pbxproj`
- Create: `Toola/Views/CodeEditorView.swift`
- Modify: `Toola/Views/EditorView.swift`

**Interfaces:**
- Produces: `CodeEditorView(text: Binding<String>)`

- [x] Add SwiftPM package references for `https://github.com/simonbs/Runestone` and `https://github.com/simonbs/TreeSitterLanguages`.
- [x] Create `CodeEditorView` as the only place importing Runestone and TreeSitter JavaScript support.
- [x] Configure JavaScript highlighting, line numbers, selected line highlight, and monospaced editor styling.
- [x] Confirm fallback is not needed because SwiftPM dependency resolution and simulator build succeeded with Runestone.
- [x] Run `xcodebuild -resolvePackageDependencies`, then build the simulator target.

### Task 4: Full Verification

**Files:**
- Modify: tests only if behavior assertions need new identifiers.

- [x] Run `swift test`.
- [x] Run `xcodebuild -project Toola.xcodeproj -scheme Toola -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.3.1' CODE_SIGNING_ALLOWED=NO build`.
- [x] Run `xcodebuild test -project Toola.xcodeproj -scheme Toola -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.3.1' CODE_SIGNING_ALLOWED=NO`.
- [x] Capture or inspect a simulator screenshot if UI tests reveal layout ambiguity.
