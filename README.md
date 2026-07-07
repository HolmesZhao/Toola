# Toola

Toola is an experimental iOS JavaScript automation app for local scripting,
Shortcuts workflows, and developer-oriented automation.

It lets you write and run JavaScript on iPhone, connect scripts with iOS
Shortcuts, store local data, send network requests, inspect logs, edit scripts
over WebDAV, and compose small automation tasks into reusable workflows.

Toola is not currently available on the App Store. You can build it from source,
or use the ideas here with another iOS scripting app that supports Shortcuts and
local automation.

## Why Toola

Shortcuts is great at scheduling and connecting system actions, but long or
complex workflows can become fragile. Toola is designed to keep each automation
step short, explicit, scriptable, and observable:

- run a small JavaScript script from the app or Shortcuts;
- pass text into a script with `$input` / `$shortcut.input`;
- return a specific value to Shortcuts with `$result`;
- capture logs, errors, permissions, and run duration;
- split long flows into smaller reusable scripts;
- edit scripts from a computer over the local WebDAV server.

The result is a small iPhone-based automation node: Shortcuts handles scheduling,
Toola handles script execution, and optional integrations can handle more
specialized developer workflows.

## Features

- JavaScript execution through JavaScriptCore.
- Script library with folders, search, favorites, create, edit, duplicate,
  rename, and delete.
- Built-in JavaScript APIs for logs, UI messages, clipboard, storage, cache,
  keychain, networking, file export, device info, and app helpers.
- App Shortcuts support:
  - `Run Toola Script`
  - `Run Toola Script in Background`
- Permission declarations per script for sensitive APIs.
- Run result screen with logs, errors, duration, and exported diagnostics.
- Local WebDAV server for editing `main.js` files from VS Code, Antigravity, or
  any WebDAV-capable client.
- Optional WebDriverAgent bridge for controlling an already-running local WDA
  runner in development and testing workflows.
- Privacy manifest included for App Store-style build validation.

## Example

```javascript
const input = $input || ""
console.log("Input:", input)

$storage.set("lastRun", new Date().toISOString())

const response = $http.get("https://httpbin.org/json")
console.log(response)

$result = {
  ok: true,
  lastRun: $storage.get("lastRun")
}
```

## Shortcuts Workflow Pattern

For reliable Shortcuts automation, keep each Toola action short. A practical
pattern is:

1. Shortcuts schedules or receives a trigger.
2. Shortcuts calls a small Toola script.
3. The script performs one focused action.
4. The script returns a concise result through `$result`.
5. Shortcuts decides the next step.

This mirrors the way code is usually refactored: split long procedures into
small functions that are easier to retry, debug, and reuse.

## WebDAV Editing

Toola can expose the local script tree over WebDAV.

In the app, open Settings, start the Web Server, then connect from your computer
to the shown address, for example:

```text
http://PHONE_IP:PORT/
```

Scripts are exposed as folders with a `main.js` file:

```text
/
  Work/
    Parser/
      main.js
  Demo/
    Network Demo/
      main.js
```

Saving `main.js` from a WebDAV client updates the matching Toola script.

## WebDriverAgent

Toola includes an optional `$wda` bridge for talking to an already-running
WebDriverAgent server, usually at:

```text
http://localhost:8100
```

This is intended for development, testing, and personal device automation
experiments. WDA is not bundled with Toola, and scripts that use it must declare
the `wda` permission.

Use this responsibly and only on devices, apps, and workflows you are allowed to
operate.

## Requirements

- iOS 16 or later.
- Xcode with Swift 6 support.
- A configured Apple development team for installing on a physical device.

The reusable runtime code is also available as the `ToolaCore` Swift package
target.

## Build

Open the project in Xcode:

```text
Toola.xcodeproj
```

Then select the `Toola` scheme, choose your device or simulator, update the
bundle identifier / signing team if needed, and run.

Command-line build:

```bash
xcodebuild \
  -project Toola.xcodeproj \
  -scheme Toola \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run Swift package tests:

```bash
swift test
```

## Project Structure

```text
Toola/                    iOS app target and SwiftUI screens
Toola/Views/              App UI
Sources/ToolaCore/        Script model, store, runtime, permissions, bridges
Tests/ToolaCoreTests/     Swift package tests
ToolaTests/               iOS app tests
ToolaUITests/             UI tests
Vendor/GCDWebServer/      Vendored WebDAV server dependency
docs/superpowers/         Design notes and implementation plans
```

## Privacy

Toola is designed for local-first automation. Scripts and run data are stored in
the app container unless your own scripts send data elsewhere.

The app includes a privacy manifest and declares required-reason API usage for:

- app-scoped `UserDefaults`;
- file metadata inside the app container;
- disk space display.

The local WebDAV server is only used when you start it from Toola Settings.

## Status

Toola is a personal, experimental automation toolkit. APIs may change while the
project is still evolving.

Contributions, experiments, and issue reports are welcome.
