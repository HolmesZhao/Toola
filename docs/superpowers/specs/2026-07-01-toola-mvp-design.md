# Toola MVP Design

## Context

`sa.md` describes a mobile JavaScript automation platform similar to JSBox. The first build should produce a runnable iOS app named Toola that completes the MVP loop: create a script, edit it, run it, call basic native capabilities, review logs, and manage simple permissions.

The repository starts as a blank git repo containing only `sa.md`, so the implementation will create the iOS project, app source, core runtime code, and tests from scratch.

## Scope

Toola MVP includes:

- Script list, search, create, edit, rename, duplicate, delete, and favorite toggling.
- Local persistence using the app Documents directory with one folder per script containing `manifest.json` and `main.js`.
- JavaScript execution through JavaScriptCore.
- `console.log` capture, error capture, run duration, and a console screen.
- Native JavaScript APIs: `$ui.alert`, `$ui.toast`, `$clipboard.text`, `$http.get`, `$http.post`, `$storage.set`, `$storage.get`, `$storage.remove`.
- Simple permission prompts for clipboard, network, storage, and UI APIs.
- Basic settings screen with app name, script count, and storage location copy.
- Starter templates so first launch has useful examples.

Out of scope for this MVP:

- Script market, remote script auto-install, package manager, Git sync, iCloud sync, WidgetKit, App Intents, share extension, camera/photo/location/contact/calendar APIs, breakpoint debugging, Monaco/CodeMirror editor, and multi-file script projects.

## Architecture

The app uses SwiftUI for screens and JavaScriptCore for script execution. A small core layer is kept independent from SwiftUI where possible so it can be tested with Swift Package Manager. The Xcode iOS app target compiles the SwiftUI app and the same core files.

Core units:

- `ScriptManifest`: Codable metadata and permission declaration.
- `Script`: in-memory model combining manifest, code, and file location.
- `ScriptStore`: file-backed CRUD for scripts.
- `LogEntry` and `RunResult`: captured runtime output.
- `PermissionManager`: tracks per-script permission decisions.
- `ToolaStorage`: per-script key-value storage.
- `ScriptRuntime`: owns JavaScriptCore execution and bridge injection.

UI units:

- `AppModel`: ObservableObject binding stores, runtime state, alerts, and toasts.
- `ScriptListView`: home/list/search/create actions.
- `EditorView`: code editor, metadata editing, permission declarations, and run button.
- `ConsoleView`: latest run logs and errors.
- `SettingsView`: basic app status and reset actions.

## Data Flow

1. User creates or opens a script from `ScriptListView`.
2. `EditorView` edits `manifest.json` fields and `main.js` text through `ScriptStore`.
3. User taps Run.
4. `AppModel` asks `ScriptRuntime` to run the current script.
5. Runtime checks declared permissions through `PermissionManager` before bridge calls.
6. Runtime injects `console`, `$ui`, `$clipboard`, `$http`, and `$storage` into a fresh `JSContext`.
7. Logs and errors are converted into `LogEntry` values and stored on the selected script run.
8. UI updates console and displays alert/toast events emitted by `$ui`.

## Permission Behavior

The MVP uses simple per-script decisions stored in `UserDefaults`.

- If a script declares a permission and it has no stored decision, running or calling that API prompts the user.
- If allowed, the API call continues.
- If denied, the bridge records an error log and returns a safe value.
- Clipboard, network, storage, and UI are the only enforced permissions in the MVP.

This is intentionally stricter than silent execution while avoiding the complexity of domain-level network allowlists in the first build.

## UI Design

Toola should feel like a compact workbench, not a marketing page.

- Main screen: navigation split by tabs for Scripts, Console, Settings.
- Scripts tab: searchable list with favorite markers, metadata subtitle, and toolbar add button.
- Editor: native SwiftUI `TextEditor` for code, compact metadata fields, permission toggles, Run and Save actions.
- Console: grouped log rows with level, timestamp, message, and duration summary.
- Settings: minimal operational controls.

The MVP intentionally uses native `TextEditor` instead of CodeMirror. CodeMirror is valuable, but it adds a `WKWebView` bridge and local editor asset complexity before the runtime is proven.

## Testing

Swift Package tests cover:

- Manifest encoding/decoding.
- ScriptStore create, update, duplicate, delete, and search behavior using a temporary directory.
- PermissionManager default, allow, and deny behavior.
- ToolaStorage set/get/remove isolation by script id.
- ScriptRuntime `console.log`, `$storage`, `$clipboard`, and error capture behavior using fake bridge dependencies.

Build verification covers:

- `swift test` for core behavior.
- `xcodebuild` simulator build for the iOS app target.

## Acceptance Criteria

- Opening the repo in Xcode shows an iOS app named Toola.
- The app builds for an available iOS simulator.
- First launch seeds example scripts.
- User can create, edit, save, delete, duplicate, favorite, search, and run scripts.
- Running a script captures `console.log` output and JavaScript errors.
- `$ui.alert`, `$ui.toast`, `$clipboard.text`, `$http.get`, `$http.post`, and `$storage` APIs exist.
- Basic permission decisions are persisted per script and respected by bridge calls.
- Console shows latest run logs, errors, and duration.
- `swift test` passes.
- `xcodebuild` simulator build passes.
