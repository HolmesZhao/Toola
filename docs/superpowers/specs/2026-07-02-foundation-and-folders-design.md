# Toola Foundation API and Script Folders Design

## Goal

Toola should provide a practical JSBox Foundation-compatible subset for scripts, without copying every JSBox API. The implementation should keep script APIs familiar to JSBox users while staying scoped to capabilities that Toola can support and verify in the current iOS app.

Toola should also support a two-level script library: folders at the top level and scripts inside folders. Built-in example scripts should live under a `Demo` folder instead of appearing as unrelated single scripts.

## Foundation Scope

Toola will expose these globals in JavaScriptCore:

- `$device`
- `$app`
- `$system`
- `$http`
- `$network`
- `$cache`
- `$keychain`
- `$thread`
- `$delay`
- `$wait`
- `$timer`
- `$clipboard`

Toola will not expose these JSBox APIs:

- `$device.isJailbroken`
- `$app.autoKeyboardEnabled`
- `$app.keyboardToolbarEnabled`
- `$prefs`
- `$l10n`
- `$app.strings`
- `$system.makeIcon`

## Module Behavior

### Device

Implement:

- `$device.info`
- `$device.ssid`
- `$device.networkType`
- `$device.space`
- `$device.taptic(level)`
- `$device.wlanAddress`
- `$device.isDarkMode`
- `$device.isIphoneX`, `$device.isIphonePlus`, `$device.isIpad`, `$device.isIpadPro`
- `$device.hasTouchID`
- `$device.hasFaceID`
- `$device.isVoiceOverOn`

`$device.isJailbroken` is intentionally absent.

Device APIs require the existing `device` permission. APIs that iOS cannot provide reliably without extra entitlements should return a safe fallback and log a warning instead of crashing.

### App

Implement:

- `$app.theme`
- `$app.minSDKVer`
- `$app.minOSVer`
- `$app.tips(message)`
- `$app.info`
- `$app.idleTimerDisabled`
- `$app.close(delay)`
- `$app.isDebugging`
- `$app.env`
- `$env`
- `$app.widgetIndex`
- `$app.rotateDisabled`
- `$app.openURL(url)`
- `$app.openBrowser(options)`
- `$app.runScript(name)`
- `$app.listen(handlers)`
- `$app.notify(event)`

Keyboard avoidance APIs are intentionally absent.

App APIs that affect UI require the `ui` permission. URL opening requires `device` permission because it leaves Toola.

### System

Implement:

- `$system.brightness`
- `$system.volume`
- `$system.call(number)`
- `$system.sms(number)`
- `$system.mailto(email)`
- `$system.facetime(number)`
- `$system.exportToFiles(options)`

`$system.makeIcon` is intentionally absent.

`exportToFiles` is Toola-specific. It should export text or file data through a document picker/share controller so the user can save to the iOS Files app. The script API should accept:

```js
$system.exportToFiles({
  name: "report.txt",
  text: "Hello",
  handler: function(result) {
    console.log(result.success)
  }
})
```

or:

```js
$system.exportToFiles({
  name: "payload.bin",
  data: "...",
  handler: function(result) {}
})
```

Export requires the `file` permission and user confirmation through system UI.

### Network

Implement only:

- `$http.get(optionsOrUrl)`
- `$http.post(optionsOrUrl)`
- `$http.download(optionsOrUrl)`
- `$network.proxy_settings`

Do not implement:

- `$http.request`
- `$http.upload`
- `$http.startServer`
- `$http.stopServer`
- `$http.shorten`
- `$http.lengthen`
- `$network.ifa_data`
- `$network.interfaces`
- `$network.startPinging`
- `$network.stopPinging`

`get`, `post`, and `download` should accept JSBox-style option objects with `url`, `header`, `body`, `timeout`, `proxy`, `progress`, and `handler`. A string URL shorthand is also supported. Synchronous return should continue to work for existing Toola scripts, but handler callbacks should be supported for JSBox-style examples.

Network APIs require the `network` permission. UI should not block while HTTP runs; the existing background run behavior remains required.

### Cache

Implement all documented cache APIs:

- `$cache.set(key, object)`
- `$cache.setAsync(options)`
- `$cache.get(key)`
- `$cache.getAsync(options)`
- `$cache.remove(key)`
- `$cache.removeAsync(options)`
- `$cache.clear()`
- `$cache.clearAsync(options)`

Cache values should support JSON-compatible JavaScript values. Data is scoped by script id. Async variants can dispatch callbacks on the script context after the operation completes; they do not need to create a general-purpose JavaScript event loop beyond the script runtime session.

Cache requires the `storage` permission.

### Keychain

Implement all documented keychain APIs:

- `$keychain.set(key, value, domain)`
- `$keychain.get(key, domain)`
- `$keychain.remove(key, domain)`
- `$keychain.clear(domain)`
- `$keychain.keys(domain)`

Keychain values are strings. Domain is part of the namespace. If no domain is provided for set/get/remove, Toola namespaces by script id to avoid cross-script leakage. `clear` and `keys` require a domain.

Keychain requires a new `keychain` permission.

### Thread

Implement all documented thread helpers:

- `$thread.background(optionsOrFunction)`
- `$thread.main(optionsOrFunction)`
- `$delay(seconds, handler)`
- `$wait(seconds)`
- `$timer.schedule(options)`

Callbacks should execute in the running script context. Timers must be invalidatable through `invalidate()`. Delayed tasks must be cancellable through `cancel()`.

For the MVP implementation, scheduled callbacks only need to live for the current script run. Persisting timers after a script finishes is out of scope.

### Clipboard

Implement all documented clipboard APIs:

- `$clipboard.text`
- `$clipboard.image`
- `$clipboard.items`
- `$clipboard.phoneNumbers`
- `$clipboard.phoneNumber`
- `$clipboard.links`
- `$clipboard.link`
- `$clipboard.emails`
- `$clipboard.email`
- `$clipboard.dates`
- `$clipboard.date`
- `$clipboard.setTextLocalOnly(text)`
- `$clipboard.set(options)`
- `$clipboard.copy(options)`
- `$clipboard.clear()`

Clipboard APIs require the existing `clipboard` permission. Image/data support should use base64 strings in JavaScript-facing values for the first implementation; native image objects are out of scope until Toola has a broader JS object bridge.

## Permission Model

Add `keychain` to `Permission`. Existing permissions remain:

- `ui`
- `clipboard`
- `network`
- `storage`
- `file`
- `share`
- `device`
- `keychain`

Every new demo script should declare the permissions it needs. Runtime behavior for missing permissions remains: do not present an inline modal from the editor; show a toast directing the user to the dedicated Permissions page.

## Script Folder Model

Add `folderPath` to `ScriptManifest`.

Rules:

- Empty `folderPath` means root-level script.
- For this milestone, UI supports exactly one folder level.
- Store folder path as a string to leave room for future multi-level folders.
- Search should include scripts in folders and show matching scripts with folder context.
- Folder rows should appear in the script list. Tapping a folder opens a list scoped to that folder.
- Scripts inside a folder should open the same editor.

The existing on-disk script storage can stay one directory per script id. Folder membership is metadata, not filesystem layout. This avoids moving user scripts during migration.

## Demo Content

Default seeded scripts should move into a `Demo` folder. Add examples for:

- Device Demo
- App Demo
- System Export Demo
- Network Demo
- Cache Demo
- Keychain Demo
- Thread Demo
- Clipboard Demo

Existing Clean Clipboard, API Probe, and Storage Note examples should be kept under `Demo` only if they remain runnable after the new Foundation APIs are added. If they are kept, update their code and declared permissions to match the current runtime APIs.

## UI Design

Script list root:

- Shows folder rows first, then root scripts.
- Demo folder is visible after reset/first launch.
- Folder row uses a folder icon and count of contained scripts.

Folder detail:

- Shows scripts in that folder.
- Keeps the same search behavior within the folder.
- New Script inside a folder creates the script in that folder.

Editor:

- Existing focused editor behavior remains.
- Unsaved-change prompt remains.
- Permissions remain a dedicated page.
- Run Result remains a dedicated page.

## Testing

Core tests:

- Runtime exposes each supported Foundation module.
- Runtime omits explicitly excluded APIs.
- Network accepts string and option forms for get/post/download.
- Cache set/get/remove/clear and Async callbacks work.
- Keychain set/get/remove/keys/clear namespaces correctly.
- Thread delay/timer cancellation works for the runtime session.
- Clipboard parsing helpers work for text links/emails/phones/dates.
- ScriptStore persists `folderPath` and loads folder membership.
- Seed templates create Demo folder scripts.

UI tests:

- Root list shows Demo folder.
- Tapping Demo opens demo scripts.
- A demo script opens in editor.
- Permissions for a demo script are edited in the dedicated Permissions page.
- Running a demo script shows Run Result page.
- Search finds scripts inside Demo.
- Creating a script while inside Demo saves it to Demo.

Verification:

- `swift test`
- Build iOS Apps plugin `test_sim` full suite
- Build iOS Apps plugin run/snapshot proof for Demo folder navigation
