# Toola

Toola 是一个实验性的 iOS JavaScript 自动化 App，用于本地脚本、快捷指令流程和开发者自动化场景。

Toola is an experimental iOS JavaScript automation app for local scripting,
Shortcuts workflows, and developer-oriented automation.

> 当前 Toola 还没有上架 App Store。你可以从源码构建安装，也可以把这里的设计思路用在其他支持快捷指令和本地脚本的 iOS 脚本 App 上。
>
> Toola is not currently available on the App Store. You can build it from
> source, or reuse the ideas here with another iOS scripting app that supports
> Shortcuts and local automation.

## 为什么做 Toola / Why Toola

iOS 快捷指令很适合做调度、触发和系统动作编排，但复杂流程写长以后会变得难调试，也容易遇到单个 Action 超时。Toola 的目标是把自动化拆成更短、更明确、可观察、可复用的脚本步骤。

Shortcuts is great at scheduling and connecting system actions, but long or
complex workflows can become fragile. Toola keeps each automation step short,
explicit, scriptable, and observable.

Toola 可以做这些事：

- 在 iPhone 上编写和运行 JavaScript；
- 通过快捷指令运行脚本；
- 用 `$input` / `$shortcut.input` 接收快捷指令输入；
- 用 `$result` 把结果返回给快捷指令；
- 查看日志、错误、权限和运行耗时；
- 把长流程拆成多个短脚本；
- 通过本地 WebDAV 服务在电脑上编辑 `main.js`。

Toola can:

- run JavaScript from the app or Shortcuts;
- receive Shortcuts input through `$input` / `$shortcut.input`;
- return values to Shortcuts through `$result`;
- capture logs, errors, permissions, and run duration;
- split long workflows into smaller reusable scripts;
- edit scripts from a computer over the local WebDAV server.

## 功能 / Features

- 基于 JavaScriptCore 执行 JavaScript。
- 脚本列表、文件夹、搜索、收藏、创建、编辑、复制、重命名和删除。
- 内置日志、UI、剪贴板、存储、缓存、钥匙串、网络请求、文件导出、设备信息和 App helper API。
- 支持 App Shortcuts：
  - `Run Toola Script`
  - `Run Toola Script in Background`
- 每个脚本可以声明敏感 API 权限。
- 运行结果页展示日志、错误、耗时和诊断导出。
- 本地 WebDAV 服务，可从 VS Code、Antigravity 或其他 WebDAV 客户端编辑脚本。
- 可选 WebDriverAgent bridge，用于连接已经运行的本地 WDA Runner。
- 内置隐私清单，方便按 App Store 风格做构建校验。

English summary:

- JavaScript execution through JavaScriptCore.
- Script library with folders, search, favorites, create, edit, duplicate,
  rename, and delete.
- Built-in APIs for logs, UI messages, clipboard, storage, cache, keychain,
  networking, file export, device info, and app helpers.
- App Shortcuts support.
- Per-script permission declarations for sensitive APIs.
- Run result screen with logs, errors, duration, and exported diagnostics.
- Local WebDAV server for editing `main.js` files from a computer.
- Optional WebDriverAgent bridge for development and testing workflows.
- Privacy manifest included for App Store-style build validation.

## 示例 / Example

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

## 快捷指令工作流 / Shortcuts Workflow Pattern

为了让快捷指令流程更稳定，建议每个 Toola 脚本只做一件短任务。一个实用模式是：

1. 快捷指令负责定时、自动化或接收触发。
2. 快捷指令调用一个短的 Toola 脚本。
3. 脚本执行一个明确动作。
4. 脚本通过 `$result` 返回简短结果。
5. 快捷指令根据结果决定下一步。

For reliable Shortcuts automation, keep each Toola action short:

1. Shortcuts schedules or receives a trigger.
2. Shortcuts calls a small Toola script.
3. The script performs one focused action.
4. The script returns a concise result through `$result`.
5. Shortcuts decides the next step.

这和写代码时拆函数类似：长流程拆成小函数之后，更容易重试、调试和复用。

## WebDAV 编辑 / WebDAV Editing

Toola 可以通过 WebDAV 暴露本地脚本目录，方便在电脑上编辑脚本。

在 App 里打开 Settings，启动 Web Server，然后用电脑连接显示出来的地址，例如：

```text
http://PHONE_IP:PORT/
```

脚本会以文件夹和 `main.js` 的形式暴露：

```text
/
  Work/
    Parser/
      main.js
  Demo/
    Network Demo/
      main.js
```

在 WebDAV 客户端保存 `main.js` 后，Toola 会更新对应脚本。

Toola can expose the local script tree over WebDAV. Saving `main.js` from a
WebDAV client updates the matching Toola script.

## WebDriverAgent

Toola 包含一个可选的 `$wda` bridge，可以连接已经运行的 WebDriverAgent server，常见地址是：

```text
http://localhost:8100
```

这个能力主要用于开发、测试和个人设备自动化实验。Toola 不内置 WDA，使用 `$wda` 的脚本必须声明 `wda` 权限。

请只在你有权操作的设备、App 和流程里使用它。

Toola includes an optional `$wda` bridge for talking to an already-running
WebDriverAgent server. WDA is not bundled with Toola, and scripts that use it
must declare the `wda` permission.

Use this responsibly and only on devices, apps, and workflows you are allowed to
operate.

## 系统要求 / Requirements

- iOS 16 或更高版本。
- 支持 Swift 6 的 Xcode。
- 如果要安装到真机，需要配置 Apple development team。

The reusable runtime code is also available as the `ToolaCore` Swift package
target.

## 构建 / Build

用 Xcode 打开：

```text
Toola.xcodeproj
```

选择 `Toola` scheme，选择模拟器或真机，按需修改 bundle identifier / signing team，然后运行。

命令行构建：

```bash
xcodebuild \
  -project Toola.xcodeproj \
  -scheme Toola \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

运行 Swift Package 测试：

```bash
swift test
```

## 项目结构 / Project Structure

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

## 隐私 / Privacy

Toola 是 local-first 的个人自动化工具。脚本和运行数据默认保存在 App container 内，除非你自己的脚本主动把数据发送到其他地方。

Toola includes a privacy manifest and declares required-reason API usage for:

- app-scoped `UserDefaults`;
- file metadata inside the app container;
- disk space display.

本地 WebDAV server 只有在你从 Toola Settings 手动启动时才会运行。

The local WebDAV server only runs when you start it from Toola Settings.

## 状态 / Status

Toola 目前是一个个人实验性的自动化工具箱，API 还可能继续变化。

Toola is a personal, experimental automation toolkit. APIs may change while the
project is still evolving.

欢迎 issue、实验和改进建议。

Contributions, experiments, and issue reports are welcome.
