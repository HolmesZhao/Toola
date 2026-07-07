import Foundation
import JavaScriptCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

public protocol ToolaClipboard: AnyObject {
    var text: String { get set }
}

public final class InMemoryClipboard: ToolaClipboard {
    public var text: String

    public init(text: String = "") {
        self.text = text
    }
}

public protocol ToolaHTTPClient {
    func get(_ url: String) throws -> String
    func post(_ url: String, body: String?) throws -> String
    func download(_ url: String) throws -> String
}

public struct StubHTTPClient: ToolaHTTPClient {
    public init() {}

    public func get(_ url: String) throws -> String {
        "GET \(url)"
    }

    public func post(_ url: String, body: String?) throws -> String {
        "POST \(url) \(body ?? "")"
    }

    public func download(_ url: String) throws -> String {
        "DOWNLOAD \(url)"
    }
}

public struct URLSessionHTTPClient: ToolaHTTPClient {
    public init() {}

    public func get(_ url: String) throws -> String {
        try request(url: url, method: "GET", body: nil)
    }

    public func post(_ url: String, body: String?) throws -> String {
        try request(url: url, method: "POST", body: body)
    }

    public func download(_ url: String) throws -> String {
        try request(url: url, method: "GET", body: nil)
    }

    private func request(url: String, method: String, body: String?) throws -> String {
        guard let requestURL = URL(string: url) else {
            throw RuntimeBridgeError.invalidURL(url)
        }

        var request = URLRequest(url: requestURL)
        request.httpMethod = method
        if let body {
            request.httpBody = Data(body.utf8)
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }

        let semaphore = DispatchSemaphore(value: 0)
        let responseBox = HTTPResponseBox()
        URLSession.shared.dataTask(with: request) { data, _, error in
            responseBox.data = data
            responseBox.error = error
            semaphore.signal()
        }.resume()
        semaphore.wait()

        if let responseError = responseBox.error {
            throw responseError
        }
        return String(data: responseBox.data ?? Data(), encoding: .utf8) ?? ""
    }
}

private final class HTTPResponseBox: @unchecked Sendable {
    var data: Data?
    var error: Error?
}

public enum RuntimeBridgeError: Error, LocalizedError {
    case invalidURL(String)
    case invalidImageData
    case invalidImageCrop
    case imageCropUnsupported

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url): "Invalid URL: \(url)"
        case .invalidImageData: "Invalid image data."
        case .invalidImageCrop: "Invalid image crop rectangle."
        case .imageCropUnsupported: "Image crop is unsupported on this platform."
        }
    }
}

public struct ScriptRuntimeEnvironment: @unchecked Sendable {
    public var permissionManager: PermissionManager
    public var storage: ToolaStorage
    public var clipboard: ToolaClipboard
    public var httpClient: ToolaHTTPClient
    public var wdaClient: ToolaWDAClient
    public var cacheStore: ToolaCacheStore
    public var keychainStore: ToolaKeychainStore
    public var deviceInfoProvider: ToolaDeviceInfoProvider
    public var systemActions: ToolaSystemActions
    public var appInfo: ToolaAppInfo
    public var scriptRunner: ToolaScriptRunner
    public var scheduler: ToolaScheduler
    public var shortcutInput: String
    public var alertHandler: (String) -> Void
    public var toastHandler: (String) -> Void

    public init(
        permissionManager: PermissionManager,
        storage: ToolaStorage,
        clipboard: ToolaClipboard,
        httpClient: ToolaHTTPClient,
        wdaClient: ToolaWDAClient = URLSessionWDAClient(),
        cacheStore: ToolaCacheStore = InMemoryCacheStore(),
        keychainStore: ToolaKeychainStore = InMemoryKeychainStore(),
        deviceInfoProvider: ToolaDeviceInfoProvider = StaticDeviceInfoProvider(),
        systemActions: ToolaSystemActions = NoopSystemActions(),
        appInfo: ToolaAppInfo = ToolaAppInfo(),
        scriptRunner: ToolaScriptRunner = NoopScriptRunner(),
        scheduler: ToolaScheduler = ImmediateScheduler(),
        shortcutInput: String = "",
        alertHandler: @escaping (String) -> Void = { _ in },
        toastHandler: @escaping (String) -> Void = { _ in }
    ) {
        self.permissionManager = permissionManager
        self.storage = storage
        self.clipboard = clipboard
        self.httpClient = httpClient
        self.wdaClient = wdaClient
        self.cacheStore = cacheStore
        self.keychainStore = keychainStore
        self.deviceInfoProvider = deviceInfoProvider
        self.systemActions = systemActions
        self.appInfo = appInfo
        self.scriptRunner = scriptRunner
        self.scheduler = scheduler
        self.shortcutInput = shortcutInput
        self.alertHandler = alertHandler
        self.toastHandler = toastHandler
    }
}

public struct ScriptRuntime {
    public init() {}

    public func validateSyntax(_ code: String) -> SyntaxDiagnostic? {
        let context = JSContext()
        var exceptionMessage: String?
        context?.exceptionHandler = { _, exception in
            exceptionMessage = exception?.toString()
        }

        context?.evaluateScript("new Function(\(Self.javaScriptStringLiteral(code)))")

        if let exceptionMessage, !exceptionMessage.isEmpty {
            return SyntaxDiagnostic(message: exceptionMessage)
        }
        return nil
    }

    public func run(script: Script, environment: ScriptRuntimeEnvironment) -> RunResult {
        let startedAt = Date()
        var logs: [LogEntry] = []

        func append(_ level: LogLevel, _ message: String) {
            logs.append(LogEntry(scriptId: script.id, level: level, message: message))
        }

        func allowed(_ permission: Permission) -> Bool {
            if environment.permissionManager.isAllowed(script: script, permission: permission) {
                return true
            }
            append(.permission, "Permission denied: \(permission.rawValue)")
            return false
        }

        let context = JSContext()
        context?.exceptionHandler = { _, exception in
            append(.error, exception?.toString() ?? "Unknown JavaScript error")
        }

        let logBlock: @convention(block) (String) -> Void = { message in
            append(.info, message)
        }
        context?.setObject(logBlock, forKeyedSubscript: "__toolaLog" as NSString)

        let shortcutInputBlock: @convention(block) () -> String = {
            environment.shortcutInput
        }
        context?.setObject(shortcutInputBlock, forKeyedSubscript: "__toolaShortcutInput" as NSString)

        let cropImageBlock: @convention(block) (String, Double, Double, Double, Double, Double) -> String = { base64, x, y, width, height, scale in
            do {
                let result = try Self.croppedPNG(
                    base64,
                    x: x,
                    y: y,
                    width: width,
                    height: height,
                    scale: scale
                )
                append(
                    .network,
                    "WDA screenshot crop original=\(result.originalWidth)x\(result.originalHeight) rect=\(result.cropX),\(result.cropY),\(result.cropWidth),\(result.cropHeight)"
                )
                return result.base64
            } catch {
                append(.error, error.localizedDescription)
                return base64
            }
        }
        context?.setObject(cropImageBlock, forKeyedSubscript: "__toolaCropPNG" as NSString)

        let appThemeBlock: @convention(block) () -> String = {
            environment.appInfo.theme
        }
        context?.setObject(appThemeBlock, forKeyedSubscript: "__toolaAppTheme" as NSString)

        let appMinSDKVerBlock: @convention(block) () -> String = {
            environment.appInfo.minSDKVer
        }
        context?.setObject(appMinSDKVerBlock, forKeyedSubscript: "__toolaAppMinSDKVer" as NSString)

        let appMinOSVerBlock: @convention(block) () -> String = {
            environment.appInfo.minOSVer
        }
        context?.setObject(appMinOSVerBlock, forKeyedSubscript: "__toolaAppMinOSVer" as NSString)

        let appInfoJSONBlock: @convention(block) () -> String = {
            environment.appInfo.infoJSON
        }
        context?.setObject(appInfoJSONBlock, forKeyedSubscript: "__toolaAppInfoJSON" as NSString)

        let appIdleTimerDisabledBlock: @convention(block) () -> Bool = {
            environment.appInfo.idleTimerDisabled
        }
        context?.setObject(appIdleTimerDisabledBlock, forKeyedSubscript: "__toolaAppIdleTimerDisabled" as NSString)

        let appIsDebuggingBlock: @convention(block) () -> Bool = {
            environment.appInfo.isDebugging
        }
        context?.setObject(appIsDebuggingBlock, forKeyedSubscript: "__toolaAppIsDebugging" as NSString)

        let appEnvBlock: @convention(block) () -> Int = {
            environment.appInfo.env
        }
        context?.setObject(appEnvBlock, forKeyedSubscript: "__toolaAppEnv" as NSString)

        let appWidgetIndexBlock: @convention(block) () -> Int = {
            environment.appInfo.widgetIndex
        }
        context?.setObject(appWidgetIndexBlock, forKeyedSubscript: "__toolaAppWidgetIndex" as NSString)

        let appRotateDisabledBlock: @convention(block) () -> Bool = {
            environment.appInfo.rotateDisabled
        }
        context?.setObject(appRotateDisabledBlock, forKeyedSubscript: "__toolaAppRotateDisabled" as NSString)

        let appOpenURLBlock: @convention(block) (String) -> Bool = { url in
            guard allowed(.device) else { return false }
            return environment.systemActions.open(url: url)
        }
        context?.setObject(appOpenURLBlock, forKeyedSubscript: "__toolaAppOpenURL" as NSString)

        let appPreviewBlock: @convention(block) (String) -> Bool = { imageBase64 in
            guard allowed(.ui) else { return false }
            return environment.systemActions.preview(imageBase64: imageBase64)
        }
        context?.setObject(appPreviewBlock, forKeyedSubscript: "__toolaAppPreview" as NSString)

        let appRunScriptBlock: @convention(block) (String) -> Bool = { name in
            guard let code = environment.scriptRunner.scriptCode(name: name) else {
                return false
            }
            context?.evaluateScript(code)
            return true
        }
        context?.setObject(appRunScriptBlock, forKeyedSubscript: "__toolaAppRunScript" as NSString)

        let alertBlock: @convention(block) (String) -> Void = { message in
            guard allowed(.ui) else { return }
            append(.info, "Alert: \(message)")
            environment.alertHandler(message)
        }
        context?.setObject(alertBlock, forKeyedSubscript: "__toolaAlert" as NSString)

        let toastBlock: @convention(block) (String) -> Void = { message in
            guard allowed(.ui) else { return }
            append(.info, "Toast: \(message)")
            environment.toastHandler(message)
        }
        context?.setObject(toastBlock, forKeyedSubscript: "__toolaToast" as NSString)

        let clipboardGetBlock: @convention(block) () -> String = {
            guard allowed(.clipboard) else { return "" }
            return environment.clipboard.text
        }
        context?.setObject(clipboardGetBlock, forKeyedSubscript: "__toolaClipboardGet" as NSString)

        let clipboardSetBlock: @convention(block) (String) -> Void = { value in
            guard allowed(.clipboard) else { return }
            environment.clipboard.text = value
        }
        context?.setObject(clipboardSetBlock, forKeyedSubscript: "__toolaClipboardSet" as NSString)

        let storageGetBlock: @convention(block) (String) -> String = { key in
            guard allowed(.storage) else { return "" }
            return (try? environment.storage.get(key, scriptId: script.id)) ?? ""
        }
        context?.setObject(storageGetBlock, forKeyedSubscript: "__toolaStorageGet" as NSString)

        let storageSetBlock: @convention(block) (String, String) -> Void = { key, value in
            guard allowed(.storage) else { return }
            do {
                try environment.storage.set(key, value: value, scriptId: script.id)
            } catch {
                append(.error, error.localizedDescription)
            }
        }
        context?.setObject(storageSetBlock, forKeyedSubscript: "__toolaStorageSet" as NSString)

        let storageRemoveBlock: @convention(block) (String) -> Void = { key in
            guard allowed(.storage) else { return }
            do {
                try environment.storage.remove(key, scriptId: script.id)
            } catch {
                append(.error, error.localizedDescription)
            }
        }
        context?.setObject(storageRemoveBlock, forKeyedSubscript: "__toolaStorageRemove" as NSString)

        let httpGetBlock: @convention(block) (String) -> String = { url in
            guard allowed(.network) else { return "" }
            do {
                let response = try environment.httpClient.get(url)
                append(.network, "GET \(url)")
                return response
            } catch {
                append(.error, error.localizedDescription)
                return ""
            }
        }
        context?.setObject(httpGetBlock, forKeyedSubscript: "__toolaHTTPGet" as NSString)

        let httpPostBlock: @convention(block) (String, String?) -> String = { url, body in
            guard allowed(.network) else { return "" }
            do {
                let response = try environment.httpClient.post(url, body: body)
                append(.network, "POST \(url)")
                return response
            } catch {
                append(.error, error.localizedDescription)
                return ""
            }
        }
        context?.setObject(httpPostBlock, forKeyedSubscript: "__toolaHTTPPost" as NSString)

        let httpDownloadBlock: @convention(block) (String) -> String = { url in
            guard allowed(.network) else { return "" }
            do {
                let response = try environment.httpClient.download(url)
                append(.network, "DOWNLOAD \(url)")
                return response
            } catch {
                append(.error, error.localizedDescription)
                return ""
            }
        }
        context?.setObject(httpDownloadBlock, forKeyedSubscript: "__toolaHTTPDownload" as NSString)

        let wdaLogBlock: @convention(block) (String) -> Void = { message in
            guard environment.permissionManager.isAllowed(script: script, permission: .wda) else { return }
            append(.network, message)
        }
        context?.setObject(wdaLogBlock, forKeyedSubscript: "__toolaWDALog" as NSString)

        let wdaRequestBlock: @convention(block) (String, String, String, String?, Double) -> String = { method, baseURL, path, body, timeoutMilliseconds in
            guard allowed(.wda) else { return "" }
            do {
                let normalizedMethod = method.uppercased()
                let normalizedBody = Self.normalizedOptionalBridgeString(body)
                let timeout = timeoutMilliseconds > 0 ? timeoutMilliseconds / 1000.0 : nil
                let response = try environment.wdaClient.request(
                    method: normalizedMethod,
                    baseURL: baseURL,
                    path: path,
                    body: normalizedBody,
                    timeout: timeout
                )
                return response
            } catch {
                append(.error, error.localizedDescription)
                return ""
            }
        }
        context?.setObject(wdaRequestBlock, forKeyedSubscript: "__toolaWDARequest" as NSString)

        let wdaSleepBlock: @convention(block) (Double) -> Bool = { milliseconds in
            guard allowed(.wda) else { return false }
            Thread.sleep(forTimeInterval: max(0, milliseconds) / 1000)
            return true
        }
        context?.setObject(wdaSleepBlock, forKeyedSubscript: "__toolaWDASleep" as NSString)

        let deviceInfoBlock: @convention(block) () -> String = {
            guard allowed(.device) else { return "{}" }
            return environment.deviceInfoProvider.infoJSON
        }
        context?.setObject(deviceInfoBlock, forKeyedSubscript: "__toolaDeviceInfoJSON" as NSString)

        let deviceSpaceBlock: @convention(block) () -> String = {
            guard allowed(.device) else { return "{}" }
            return environment.deviceInfoProvider.spaceJSON
        }
        context?.setObject(deviceSpaceBlock, forKeyedSubscript: "__toolaDeviceSpaceJSON" as NSString)

        let exportToFilesBlock: @convention(block) (String, String?, String?) -> Bool = { name, text, data in
            guard allowed(.file) else { return false }
            return environment.systemActions.exportToFiles(name: name, text: text, data: data)
        }
        context?.setObject(exportToFilesBlock, forKeyedSubscript: "__toolaExportToFiles" as NSString)

        let cacheSetBlock: @convention(block) (String, String) -> Bool = { key, json in
            guard allowed(.storage) else { return false }
            do {
                try environment.cacheStore.setValue(json, key: key, scriptId: script.id)
                return true
            } catch {
                append(.error, error.localizedDescription)
                return false
            }
        }
        context?.setObject(cacheSetBlock, forKeyedSubscript: "__toolaCacheSet" as NSString)

        let cacheGetBlock: @convention(block) (String) -> String? = { key in
            guard allowed(.storage) else { return nil }
            do {
                return try environment.cacheStore.value(key: key, scriptId: script.id)
            } catch {
                append(.error, error.localizedDescription)
                return nil
            }
        }
        context?.setObject(cacheGetBlock, forKeyedSubscript: "__toolaCacheGet" as NSString)

        let cacheRemoveBlock: @convention(block) (String) -> Bool = { key in
            guard allowed(.storage) else { return false }
            do {
                try environment.cacheStore.removeValue(key: key, scriptId: script.id)
                return true
            } catch {
                append(.error, error.localizedDescription)
                return false
            }
        }
        context?.setObject(cacheRemoveBlock, forKeyedSubscript: "__toolaCacheRemove" as NSString)

        let cacheClearBlock: @convention(block) () -> Bool = {
            guard allowed(.storage) else { return false }
            do {
                try environment.cacheStore.clear(scriptId: script.id)
                return true
            } catch {
                append(.error, error.localizedDescription)
                return false
            }
        }
        context?.setObject(cacheClearBlock, forKeyedSubscript: "__toolaCacheClear" as NSString)

        let keychainDomain: (String?) -> String = { domain in
            let trimmed = (domain ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? script.id : trimmed
        }

        let keychainSetBlock: @convention(block) (String, String, String?) -> Bool = { key, value, domain in
            guard allowed(.keychain) else { return false }
            do {
                return try environment.keychainStore.set(value, key: key, domain: keychainDomain(domain))
            } catch {
                append(.error, error.localizedDescription)
                return false
            }
        }
        context?.setObject(keychainSetBlock, forKeyedSubscript: "__toolaKeychainSet" as NSString)

        let keychainGetBlock: @convention(block) (String, String?) -> String? = { key, domain in
            guard allowed(.keychain) else { return nil }
            do {
                return try environment.keychainStore.get(key: key, domain: keychainDomain(domain))
            } catch {
                append(.error, error.localizedDescription)
                return nil
            }
        }
        context?.setObject(keychainGetBlock, forKeyedSubscript: "__toolaKeychainGet" as NSString)

        let keychainRemoveBlock: @convention(block) (String, String?) -> Bool = { key, domain in
            guard allowed(.keychain) else { return false }
            do {
                return try environment.keychainStore.remove(key: key, domain: keychainDomain(domain))
            } catch {
                append(.error, error.localizedDescription)
                return false
            }
        }
        context?.setObject(keychainRemoveBlock, forKeyedSubscript: "__toolaKeychainRemove" as NSString)

        let keychainClearBlock: @convention(block) (String) -> Bool = { domain in
            guard allowed(.keychain) else { return false }
            do {
                return try environment.keychainStore.clear(domain: domain)
            } catch {
                append(.error, error.localizedDescription)
                return false
            }
        }
        context?.setObject(keychainClearBlock, forKeyedSubscript: "__toolaKeychainClear" as NSString)

        let keychainKeysBlock: @convention(block) (String) -> String = { domain in
            guard allowed(.keychain) else { return "[]" }
            do {
                let data = try JSONSerialization.data(withJSONObject: environment.keychainStore.keys(domain: domain))
                return String(data: data, encoding: .utf8) ?? "[]"
            } catch {
                append(.error, error.localizedDescription)
                return "[]"
            }
        }
        context?.setObject(keychainKeysBlock, forKeyedSubscript: "__toolaKeychainKeys" as NSString)

        context?.evaluateScript(Self.bootstrapScript)
        context?.evaluateScript(script.code)
        context?.evaluateScript("__toolaDrainTasks()")
        environment.scheduler.drain()
        let shortcutOutput = Self.shortcutOutput(from: context)

        let endedAt = Date()
        let success = !logs.contains { $0.level == .error }
        return RunResult(
            scriptId: script.id,
            logs: logs,
            startedAt: startedAt,
            endedAt: endedAt,
            success: success,
            shortcutOutput: shortcutOutput
        )
    }

    private static func shortcutOutput(from context: JSContext?) -> String? {
        guard context?.evaluateScript("typeof $result !== 'undefined'")?.toBool() == true else {
            return nil
        }

        let script = """
        (function() {
          if ($result === null) return "";
          if (typeof $result === "object") {
            try { return JSON.stringify($result); } catch (e) { return String($result); }
          }
          return String($result);
        })()
        """
        return context?.evaluateScript(script)?.toString() ?? ""
    }

    private struct PNGCropResult {
        var base64: String
        var originalWidth: Int
        var originalHeight: Int
        var cropX: Int
        var cropY: Int
        var cropWidth: Int
        var cropHeight: Int
    }

    private static func croppedPNG(
        _ base64: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        scale: Double
    ) throws -> PNGCropResult {
#if canImport(CoreGraphics) && canImport(ImageIO) && canImport(UniformTypeIdentifiers)
        let imageScale = scale > 0 ? scale : 1
        let unscaledRect = CGRect(
            x: x,
            y: y,
            width: width,
            height: height
        ).integral
        let scaledRect = CGRect(
            x: x * imageScale,
            y: y * imageScale,
            width: width * imageScale,
            height: height * imageScale
        ).integral
        guard unscaledRect.width > 0, unscaledRect.height > 0 else {
            throw RuntimeBridgeError.invalidImageCrop
        }

        let parts = base64.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        let payload = parts.count == 2 ? String(parts[1]) : base64
        let prefix = parts.count == 2 ? String(parts[0]) + "," : ""

        guard let data = Data(base64Encoded: payload) else {
            throw RuntimeBridgeError.invalidImageData
        }
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw RuntimeBridgeError.invalidImageData
        }

        let imageBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let scaledOverflows = scaledRect.maxX > imageBounds.maxX || scaledRect.maxY > imageBounds.maxY
        let unscaledFits = imageBounds.contains(unscaledRect)
        let rect = imageScale != 1 && scaledOverflows && unscaledFits ? unscaledRect : scaledRect
        let cropRect = rect.intersection(imageBounds)
        guard cropRect.width > 0, cropRect.height > 0 else {
            throw RuntimeBridgeError.invalidImageCrop
        }
        guard let cropped = image.cropping(to: cropRect) else {
            throw RuntimeBridgeError.invalidImageCrop
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw RuntimeBridgeError.invalidImageData
        }
        CGImageDestinationAddImage(destination, cropped, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw RuntimeBridgeError.invalidImageData
        }

        return PNGCropResult(
            base64: prefix + output.base64EncodedString(),
            originalWidth: image.width,
            originalHeight: image.height,
            cropX: Int(cropRect.origin.x),
            cropY: Int(cropRect.origin.y),
            cropWidth: Int(cropRect.width),
            cropHeight: Int(cropRect.height)
        )
#else
        throw RuntimeBridgeError.imageCropUnsupported
#endif
    }

    private static func normalizedOptionalBridgeString(_ value: String?) -> String? {
        guard let value else { return nil }
        return value == "null" || value == "undefined" ? nil : value
    }

    private static let bootstrapScript = """
    var console = {
      log: function() {
        var message = Array.prototype.map.call(arguments, function(item) {
          if (typeof item === "object") {
            try { return JSON.stringify(item); } catch (e) { return String(item); }
          }
          return String(item);
        }).join(" ");
        __toolaLog(message);
      }
    };

    var $ui = {
      alert: function(message) { __toolaAlert(String(message)); },
      toast: function(message) { __toolaToast(String(message)); }
    };

    var $env = {
      app: 0,
      today: 1,
      action: 2,
      safari: 3,
      notification: 4,
      keyboard: 5,
      siri: 6,
      widget: 7,
      all: 8
    };

    var $shortcut = {
      input: __toolaShortcutInput()
    };
    var $input = $shortcut.input;

    function __toolaParseJSON(value, fallback) {
      try { return JSON.parse(value); } catch (e) { return fallback; }
    }

    var $device = {
      ssid: null,
      networkType: 0,
      taptic: function(level) {},
      wlanAddress: "",
      isDarkMode: false,
      isIphoneX: false,
      isIphonePlus: false,
      isIpad: false,
      isIpadPro: false,
      hasTouchID: false,
      hasFaceID: false,
      isVoiceOverOn: false
    };
    Object.defineProperty($device, "info", {
      get: function() { return __toolaParseJSON(__toolaDeviceInfoJSON(), {}); }
    });
    Object.defineProperty($device, "space", {
      get: function() { return __toolaParseJSON(__toolaDeviceSpaceJSON(), {}); }
    });

    var $app = {
      theme: __toolaAppTheme(),
      minSDKVer: __toolaAppMinSDKVer(),
      minOSVer: __toolaAppMinOSVer(),
      tips: function(message) { $ui.alert(message); },
      info: __toolaParseJSON(__toolaAppInfoJSON(), { bundleID: "com.local.Toola", version: "1.0.0", build: "1" }),
      idleTimerDisabled: __toolaAppIdleTimerDisabled(),
      close: function(delay) {},
      isDebugging: __toolaAppIsDebugging(),
      env: __toolaAppEnv(),
      widgetIndex: __toolaAppWidgetIndex(),
      rotateDisabled: __toolaAppRotateDisabled(),
      openURL: function(url) { return __toolaAppOpenURL(String(url || "")); },
      openBrowser: function(options) {
        var url = typeof options === "string" ? options : options && options.url;
        if (!url) { return false; }
        return $app.openURL(String(url));
      },
      preview: function(imageBase64) { return __toolaAppPreview(String(imageBase64 || "")); },
      runScript: function(name) { return __toolaAppRunScript(String(name || "")); },
      listen: function(handlers) { this.__listeners = handlers || {}; },
      notify: function(event) {
        var listeners = this.__listeners || {};
        var name = event && event.name;
        if (name && typeof listeners[name] === "function") {
          listeners[name](event.object);
        }
      }
    };

    var $system = {
      brightness: 0,
      volume: 0,
      call: function(number) { return $app.openURL("tel:" + String(number)); },
      sms: function(number) { return $app.openURL("sms:" + String(number)); },
      mailto: function(email) { return $app.openURL("mailto:" + String(email)); },
      facetime: function(number) { return $app.openURL("facetime:" + String(number)); },
      exportToFiles: function(options) {
        options = options || {};
        var success = __toolaExportToFiles(String(options.name || "Export.txt"), options.text == null ? null : String(options.text), options.data == null ? null : String(options.data));
        var result = { success: success };
        if (typeof options.handler === "function") { options.handler(result); }
        return result;
      }
    };

    var $clipboard = {};
    var __toolaClipboardImage = null;
    var __toolaClipboardItems = [];
    function __toolaClipboardMatches(pattern) {
      var text = $clipboard.text || "";
      var matches = text.match(pattern);
      return matches ? matches : [];
    }
    Object.defineProperty($clipboard, "text", {
      get: function() { return __toolaClipboardGet(); },
      set: function(value) { __toolaClipboardSet(String(value)); }
    });
    Object.defineProperty($clipboard, "image", {
      get: function() { return __toolaClipboardImage; },
      set: function(value) { __toolaClipboardImage = value == null ? null : String(value); }
    });
    Object.defineProperty($clipboard, "items", {
      get: function() { return __toolaClipboardItems; },
      set: function(value) { __toolaClipboardItems = Array.isArray(value) ? value : []; }
    });
    Object.defineProperty($clipboard, "links", {
      get: function() { return __toolaClipboardMatches(/https?:\\/\\/[^\\s]+/g); }
    });
    Object.defineProperty($clipboard, "link", {
      get: function() { return $clipboard.links[0] || null; }
    });
    Object.defineProperty($clipboard, "emails", {
      get: function() { return __toolaClipboardMatches(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}/gi); }
    });
    Object.defineProperty($clipboard, "email", {
      get: function() { return $clipboard.emails[0] || null; }
    });
    Object.defineProperty($clipboard, "phoneNumbers", {
      get: function() {
        return __toolaClipboardMatches(/\\b(?:\\+?\\d[\\d .-]{6,}\\d)\\b/g).filter(function(value) {
          return !/^\\d{4}-\\d{2}-\\d{2}$/.test(value);
        });
      }
    });
    Object.defineProperty($clipboard, "phoneNumber", {
      get: function() { return $clipboard.phoneNumbers[0] || null; }
    });
    Object.defineProperty($clipboard, "dates", {
      get: function() { return __toolaClipboardMatches(/\\b\\d{4}-\\d{2}-\\d{2}\\b/g); }
    });
    Object.defineProperty($clipboard, "date", {
      get: function() { return $clipboard.dates[0] || null; }
    });
    $clipboard.setTextLocalOnly = function(text) { $clipboard.text = text; };
    $clipboard.set = function(options) {
      options = options || {};
      if (options.type === "public.plain-text" || options.type === "text" || options.text !== undefined) {
        $clipboard.text = options.value !== undefined ? options.value : options.text;
        return true;
      }
      $clipboard.items = [options];
      return true;
    };
    $clipboard.copy = function(options) {
      options = options || {};
      if (options.text !== undefined) { $clipboard.text = options.text; }
      if (options.image !== undefined) { $clipboard.image = options.image; }
      if (options.items !== undefined) { $clipboard.items = options.items; }
      return true;
    };
    $clipboard.clear = function() { __toolaClipboardSet(""); };

    var $storage = {
      get: function(key) { return __toolaStorageGet(String(key)); },
      set: function(key, value) { __toolaStorageSet(String(key), String(value)); },
      remove: function(key) { __toolaStorageRemove(String(key)); }
    };

    function __toolaCacheValueFromRaw(raw) {
      if (raw === null || raw === undefined || raw === "") { return null; }
      return __toolaParseJSON(raw, null);
    }

    var $cache = {
      set: function(key, value) { return __toolaCacheSet(String(key), JSON.stringify(value)); },
      setAsync: function(options) {
        var ok = $cache.set(options.key, options.value);
        if (options && typeof options.handler === "function") { options.handler(ok); }
      },
      get: function(key) { return __toolaCacheValueFromRaw(__toolaCacheGet(String(key))); },
      getAsync: function(options) {
        var value = $cache.get(options.key);
        if (options && typeof options.handler === "function") { options.handler(value); }
      },
      remove: function(key) { return __toolaCacheRemove(String(key)); },
      removeAsync: function(options) {
        $cache.remove(options.key);
        if (options && typeof options.handler === "function") { options.handler(); }
      },
      clear: function() { return __toolaCacheClear(); },
      clearAsync: function(options) {
        $cache.clear();
        if (options && typeof options.handler === "function") { options.handler(); }
      }
    };

    var $keychain = {
      set: function(key, value, domain) { return __toolaKeychainSet(String(key), String(value), domain == null ? null : String(domain)); },
      get: function(key, domain) {
        var value = __toolaKeychainGet(String(key), domain == null ? null : String(domain));
        return value === undefined ? null : value;
      },
      remove: function(key, domain) { return __toolaKeychainRemove(String(key), domain == null ? null : String(domain)); },
      clear: function(domain) { return __toolaKeychainClear(String(domain || "")); },
      keys: function(domain) { return __toolaParseJSON(__toolaKeychainKeys(String(domain || "")), []); }
    };

    var __toolaTasks = [];
    function __toolaSchedule(handler) {
      var task = {
        cancelled: false,
        cancel: function() { this.cancelled = true; }
      };
      __toolaTasks.push(function() {
        if (!task.cancelled && typeof handler === "function") { handler(); }
      });
      return task;
    }
    function __toolaDrainTasks() {
      var safety = 0;
      while (__toolaTasks.length > 0 && safety < 100) {
        safety += 1;
        var pending = __toolaTasks.slice();
        __toolaTasks = [];
        pending.forEach(function(run) { run(); });
      }
    }

    var $thread = {
      background: function(options) {
        var handler = typeof options === "function" ? options : options && options.handler;
        return __toolaSchedule(handler);
      },
      main: function(options) {
        var handler = typeof options === "function" ? options : options && options.handler;
        if (typeof handler === "function") { handler(); }
        return { cancel: function() {} };
      }
    };
    var $delay = function(seconds, handler) {
      return __toolaSchedule(handler);
    };
    var $wait = function(seconds) {
      return Promise.resolve();
    };
    var $timer = {
      schedule: function(options) {
        var timer = {
          invalidated: false,
          invalidate: function() { this.invalidated = true; }
        };
        __toolaTasks.push(function() {
          if (!timer.invalidated && options && typeof options.handler === "function") {
            options.handler();
          }
        });
        return timer;
      }
    };

    function __toolaHTTPResponse(data) {
      return { data: data, rawData: data, response: { statusCode: 200 }, error: null };
    }
    function __toolaHTTPBodyString(body) {
      if (body === undefined || body === null) { return null; }
      if (typeof body === "string") { return body; }
      return JSON.stringify(body);
    }
    function __toolaHTTPCall(method, options) {
      var url = typeof options === "string" ? options : String((options && options.url) || "");
      var data = "";
      if (method === "GET") {
        data = __toolaHTTPGet(url);
      } else if (method === "POST") {
        data = __toolaHTTPPost(url, typeof options === "string" ? null : __toolaHTTPBodyString(options && options.body));
      } else if (method === "DOWNLOAD") {
        data = __toolaHTTPDownload(url);
      }
      var response = __toolaHTTPResponse(data);
      if (options && typeof options !== "string" && typeof options.handler === "function") {
        options.handler(response);
      }
      return data;
    }

    var $http = {
      get: function(options) { return __toolaHTTPCall("GET", options); },
      post: function(options) { return __toolaHTTPCall("POST", options); },
      download: function(options) { return __toolaHTTPCall("DOWNLOAD", options); }
    };

    function __toolaWDASortedValue(value) {
      if (value === null || value === undefined) { return value; }
      if (Array.isArray(value)) {
        return value.map(function(item) { return __toolaWDASortedValue(item); });
      }
      if (typeof value === "object") {
        var result = {};
        Object.keys(value).sort().forEach(function(key) {
          result[key] = __toolaWDASortedValue(value[key]);
        });
        return result;
      }
      return value;
    }

    function __toolaWDABodyString(body) {
      if (body === undefined || body === null) { return null; }
      if (typeof body === "string") { return body; }
      return JSON.stringify(__toolaWDASortedValue(body));
    }

    function __toolaWDAParseResponse(raw) {
      if (raw === undefined || raw === null || raw === "") { return null; }
      try { return JSON.parse(raw); } catch (e) { return { value: String(raw) }; }
    }

    function __toolaWDAValue(response) {
      return response && Object.prototype.hasOwnProperty.call(response, "value") ? response.value : response;
    }

    function __toolaWDAElementId(response) {
      var value = __toolaWDAValue(response);
      if (typeof value === "string") { return value; }
      if (!value) { return null; }
      return value.ELEMENT || value["element-6066-11e4-a52e-4f735466cecf"] || null;
    }

    function __toolaWDAPath(path) {
      path = String(path || "");
      return path.charAt(0) === "/" ? path : "/" + path;
    }

    function __toolaWDASessionPath(path) {
      path = __toolaWDAPath(path);
      if (path.indexOf("/session/") === 0) { return path; }
      if (!$wda.sessionId) { throw new Error("$wda.start() must be called before session WDA commands"); }
      return "/session/" + $wda.sessionId + (path === "/" ? "" : path);
    }

    function __toolaWDAOperationLabel(operation, method, path) {
      return "WDA " + operation + " " + String(method || "GET").toUpperCase() + " " + path;
    }

    function __toolaWDATimeoutMilliseconds(options) {
      if (!options) { return null; }
      var timeout = options.requestTimeout;
      if (timeout === undefined) { timeout = options.requestTimeoutMs; }
      if (timeout === undefined) { timeout = options.httpTimeout; }
      if (timeout === undefined) { timeout = options.httpTimeoutMs; }
      if (timeout === undefined && options.useTimeoutAsRequestTimeout) { timeout = options.timeout; }
      if (timeout === undefined || timeout === null) { return null; }
      return Math.round(__toolaWDANonnegativeMilliseconds(timeout));
    }

    function __toolaWDAResolvedRequestTimeout(options) {
      var timeout = __toolaWDATimeoutMilliseconds(options);
      if (timeout === null || timeout === undefined) {
        timeout = __toolaWDATimeoutMilliseconds({ requestTimeout: $wda.requestTimeout });
      }
      return timeout || 0;
    }

    function __toolaWDATimedRequest(operation, method, path, body, timeout) {
      var label = __toolaWDAOperationLabel(operation, method, path);
      __toolaWDALog(label + " started");
      var startedAt = Date.now();
      var raw = __toolaWDARequest(method, $wda.baseURL, path, body, Number(timeout || 0));
      __toolaWDALog(label + " finished in " + Math.max(0, Date.now() - startedAt) + "ms");
      return raw;
    }

    function __toolaWDANonnegativeMilliseconds(value) {
      var number = Number(value);
      if (!isFinite(number)) { return 0; }
      return Math.max(0, number);
    }

    function __toolaWDASleepMilliseconds(options) {
      if (typeof options === "number") { return __toolaWDANonnegativeMilliseconds(options); }
      options = options || {};
      if (options.seconds !== undefined) { return __toolaWDANonnegativeMilliseconds(options.seconds) * 1000; }
      if (options.milliseconds !== undefined) { return __toolaWDANonnegativeMilliseconds(options.milliseconds); }
      if (options.ms !== undefined) { return __toolaWDANonnegativeMilliseconds(options.ms); }
      return 0;
    }

    function __toolaWDAWaitConfig(options) {
      if (typeof options === "number") { options = { timeout: options }; }
      options = options || {};
      var timeout = options.timeout !== undefined ? options.timeout : options.timeoutMs;
      var interval = options.interval !== undefined ? options.interval : options.intervalMs;
      if (timeout === undefined) { timeout = options.milliseconds !== undefined ? options.milliseconds : options.ms; }
      if (interval === undefined) { interval = 500; }
      if (timeout === undefined) { timeout = 5000; }
      var requestTimeout = __toolaWDATimeoutMilliseconds(options);
      return {
        timeout: Math.round(__toolaWDANonnegativeMilliseconds(timeout)),
        interval: Math.max(1, Math.round(__toolaWDANonnegativeMilliseconds(interval))),
        requestTimeout: requestTimeout
      };
    }

    function __toolaWDALocator(options, value) {
      if (typeof options === "string") {
        return { using: options, value: value };
      }
      options = options || {};
      return { using: options.using, value: options.value };
    }

    function __toolaWDARequestOptionsFromLocator(options) {
      if (typeof options !== "object" || options === null) { return {}; }
      var result = {};
      ["timeout", "requestTimeout", "requestTimeoutMs", "httpTimeout", "httpTimeoutMs"].forEach(function(key) {
        if (options[key] !== undefined) { result[key] = options[key]; }
      });
      return result;
    }

    function __toolaWDADragOptions(options) {
      options = options || {};
      return {
        duration: options.duration === undefined ? 0.2 : options.duration,
        fromX: options.fromX,
        fromY: options.fromY,
        toX: options.toX,
        toY: options.toY
      };
    }

    function __toolaWDATouchDuration(options) {
      if (typeof options === "number") { return { duration: options }; }
      options = options || {};
      return { duration: options.duration === undefined ? 1 : options.duration };
    }

    function __toolaWDAScrollOptions(options) {
      return typeof options === "string" ? { direction: options } : (options || {});
    }

    function __toolaWDAInputOptions(options) {
      if (options && typeof options === "object") {
        var objectValue = options.value === undefined || options.value === null ? "" : options.value;
        var body = { value: String(objectValue) };
        if (options.frequency !== undefined) { body.frequency = options.frequency; }
        return body;
      }
      return { value: String(options === undefined || options === null ? "" : options) };
    }

    function __toolaWDAOpenOptions(options, defaultBundleId) {
      if (options && typeof options === "object") {
        var bundleId = String(options.bundleId || defaultBundleId || "");
        var sleepOptions = null;
        if (options.sleep !== undefined) { sleepOptions = options.sleep; }
        if (options.sleepMs !== undefined) { sleepOptions = options.sleepMs; }
        if (options.sleepMilliseconds !== undefined) { sleepOptions = options.sleepMilliseconds; }
        if (options.sleepSeconds !== undefined) { sleepOptions = { seconds: options.sleepSeconds }; }
        return { bundleId: bundleId, sleep: sleepOptions };
      }
      return { bundleId: String(options || defaultBundleId || ""), sleep: null };
    }

    function __toolaWDASnapshotPath(options) {
      var path = "/source?format=json";
      options = options || {};
      var excludedAttributes = options.excludedAttributes !== undefined
        ? options.excludedAttributes
        : options.excluded_attributes;
      if (excludedAttributes === undefined || excludedAttributes === null) {
        return path;
      }
      var value = Array.isArray(excludedAttributes)
        ? excludedAttributes.map(function(item) { return String(item); }).join(",")
        : String(excludedAttributes);
      if (value.length === 0) {
        return path;
      }
      return path + "&excluded_attributes=" + encodeURIComponent(value);
    }

    function __toolaWDASend(method, path, body, options) {
      method = String(method || "GET").toUpperCase();
      path = __toolaWDAPath(path);
      var hasSessionOption = options && Object.prototype.hasOwnProperty.call(options, "session");
      var useSession = hasSessionOption ? !!options.session : !!$wda.sessionId;
      var finalPath = useSession ? __toolaWDASessionPath(path) : path;
      var operation = options && options.operation ? String(options.operation) : "$wda.request";
      return __toolaWDAParseResponse(__toolaWDATimedRequest(operation, method, finalPath, __toolaWDABodyString(body), __toolaWDAResolvedRequestTimeout(options)));
    }

    function __toolaWDAElement(id) {
      id = String(id);
      return {
        id: id,
        click: function() { return $wda.request("POST", "/element/" + id + "/click", {}, { operation: "$wda.element.click" }); },
        tap: function() { return $wda.request("POST", "/element/" + id + "/click", {}, { operation: "$wda.element.tap" }); },
        doubleTap: function() { return $wda.request("POST", "/wda/element/" + id + "/doubleTap", {}, { operation: "$wda.element.doubleTap" }); },
        touchAndHold: function(options) { return $wda.request("POST", "/wda/element/" + id + "/touchAndHold", __toolaWDATouchDuration(options), { operation: "$wda.element.touchAndHold" }); },
        clear: function() { return $wda.request("POST", "/element/" + id + "/clear", {}, { operation: "$wda.element.clear" }); },
        type: function(value) { return $wda.request("POST", "/element/" + id + "/value", __toolaWDAInputOptions(value), { operation: "$wda.element.type" }); },
        text: function() { return __toolaWDAValue($wda.request("GET", "/element/" + id + "/text", null, { operation: "$wda.element.text" })); },
        value: function() { return this.attribute("value"); },
        rect: function() { return __toolaWDAValue($wda.request("GET", "/element/" + id + "/rect", null, { operation: "$wda.element.rect" })); },
        attribute: function(name) { return __toolaWDAValue($wda.request("GET", "/element/" + id + "/attribute/" + encodeURIComponent(String(name)), null, { operation: "$wda.element.attribute" })); },
        scroll: function(options) { return $wda.request("POST", "/wda/element/" + id + "/scroll", __toolaWDAScrollOptions(options), { operation: "$wda.element.scroll" }); },
        drag: function(options) { return $wda.request("POST", "/wda/element/" + id + "/dragfromtoforduration", __toolaWDADragOptions(options), { operation: "$wda.element.drag" }); },
        swipe: function(options) {
          if (typeof options === "string") { return this.scroll(options); }
          return this.drag(options || {});
        },
        raw: function(method, pathSuffix, body) {
          pathSuffix = String(pathSuffix || "");
          if (pathSuffix.length > 0 && pathSuffix.charAt(0) !== "/") { pathSuffix = "/" + pathSuffix; }
          return $wda.request(method, "/element/" + id + pathSuffix, body, { operation: "$wda.element.raw" });
        }
      };
    }

    function __toolaWDAFind(using, value, multiple, operation, requestOptions) {
      var methodPath = multiple ? "/elements" : "/element";
      requestOptions = requestOptions || {};
      if (requestOptions.timeout !== undefined && requestOptions.requestTimeout === undefined && requestOptions.requestTimeoutMs === undefined) {
        requestOptions = Object.assign({}, requestOptions, { requestTimeout: requestOptions.timeout });
      }
      var response = $wda.request("POST", methodPath, { using: using, value: value }, Object.assign({}, requestOptions, { operation: operation }));
      if (multiple) {
        var values = __toolaWDAValue(response) || [];
        return values.map(function(item) {
          return __toolaWDAElement(__toolaWDAElementId({ value: item }));
        }).filter(function(item) { return item !== null; });
      }
      var id = __toolaWDAElementId(response);
      return id ? __toolaWDAElement(id) : null;
    }

    function __toolaWDAWaitUntilExists(using, value, waitOptions, operation) {
      if (!using || value === undefined || value === null) {
        throw new Error(operation + "() requires using and value");
      }
      var config = __toolaWDAWaitConfig(waitOptions);
      var startedAt = Date.now();
      var deadline = startedAt + config.timeout;
      while (true) {
        var element = __toolaWDAFind(using, value, false, operation, { requestTimeout: config.requestTimeout });
        if (element) {
          __toolaWDALog("WDA " + operation + " found in " + Math.max(0, Date.now() - startedAt) + "ms");
          return element;
        }
        var remaining = deadline - Date.now();
        if (remaining <= 0) { break; }
        __toolaWDASleep(Math.min(config.interval, remaining));
      }
      __toolaWDALog("WDA " + operation + " timed out in " + Math.max(0, Date.now() - startedAt) + "ms");
      return null;
    }

    function __toolaWDAStatusReady(response) {
      if (response === null || response === undefined) { return false; }
      var value = __toolaWDAValue(response);
      if (value && typeof value === "object" && Object.prototype.hasOwnProperty.call(value, "ready")) {
        return value.ready === true;
      }
      return true;
    }

    var $wda = {
      sessionId: null,
      bundleId: null,
      baseURL: "http://localhost:8100",
      requestTimeout: null,
      configure: function(options) {
        options = options || {};
        if (options.baseURL !== undefined) { this.baseURL = String(options.baseURL); }
        if (options.requestTimeout !== undefined) { this.requestTimeout = options.requestTimeout; }
        if (options.requestTimeoutMs !== undefined) { this.requestTimeout = options.requestTimeoutMs; }
        if (options.httpTimeout !== undefined) { this.requestTimeout = options.httpTimeout; }
        if (options.httpTimeoutMs !== undefined) { this.requestTimeout = options.httpTimeoutMs; }
        return this;
      },
      request: function(method, path, body, options) {
        return __toolaWDASend(method, path, body, options || {});
      },
      probe: function(options) {
        var config = __toolaWDAWaitConfig(options);
        var startedAt = Date.now();
        var deadline = startedAt + config.timeout;
        var lastResponse = null;
        while (true) {
          var response = this.request("GET", "/status", null, { session: false, operation: "$wda.probe" });
          if (response !== null && response !== undefined) {
            lastResponse = response;
          }
          if (__toolaWDAStatusReady(response)) {
            var readyElapsed = Math.max(0, Date.now() - startedAt);
            __toolaWDALog("WDA $wda.probe ready in " + readyElapsed + "ms");
            return { ready: true, response: response, elapsed: readyElapsed };
          }
          var remaining = deadline - Date.now();
          if (remaining <= 0) { break; }
          __toolaWDASleep(Math.min(config.interval, remaining));
        }
        var elapsed = Math.max(0, Date.now() - startedAt);
        __toolaWDALog("WDA $wda.probe timed out in " + elapsed + "ms");
        return { ready: false, response: lastResponse, elapsed: elapsed };
      },
      sleep: function(options) {
        var milliseconds = Math.round(__toolaWDASleepMilliseconds(options));
        var startedAt = Date.now();
        var ok = __toolaWDASleep(milliseconds);
        if (ok) { __toolaWDALog("WDA $wda.sleep waited in " + Math.max(0, Date.now() - startedAt) + "ms"); }
        return ok;
      },
      start: function(options) {
        options = options || {};
        if (typeof options === "string") { options = { bundleId: options }; }
        var capabilities = options.capabilities || {
          bundleId: options.bundleId,
          platformName: options.platformName || "iOS",
          browserName: options.browserName || "firefox"
        };
        if (!capabilities.bundleId) { throw new Error("$wda.start() requires bundleId"); }
        var response = __toolaWDASend("POST", "/session", { capabilities: capabilities }, { session: false, operation: "$wda.start" });
        var value = __toolaWDAValue(response) || {};
        var sessionId = response && (response.sessionId || value.sessionId);
        if (!sessionId) { throw new Error("WDA sessionId was empty"); }
        this.sessionId = String(sessionId);
        this.bundleId = String(capabilities.bundleId);
        return this.sessionId;
      },
      stop: function() {
        if (!this.sessionId) { return null; }
        var path = "/session/" + this.sessionId;
        var response = __toolaWDAParseResponse(__toolaWDATimedRequest("$wda.stop", "DELETE", path, null));
        this.sessionId = null;
        return response;
      },
      open: function(options) {
        var config = __toolaWDAOpenOptions(options, this.bundleId);
        if (!config.bundleId) { throw new Error("$wda.open() requires bundleId"); }
        var response = this.request("POST", "/wda/apps/activate", { bundleId: config.bundleId }, { operation: "$wda.open" });
        if (config.sleep !== null && config.sleep !== undefined) {
          var milliseconds = Math.round(__toolaWDASleepMilliseconds(config.sleep));
          var startedAt = Date.now();
          var ok = __toolaWDASleep(milliseconds);
          if (ok) { __toolaWDALog("WDA $wda.open sleep waited in " + Math.max(0, Date.now() - startedAt) + "ms"); }
        }
        return response;
      },
      activate: function(bundleId) {
        bundleId = String(bundleId || this.bundleId || "");
        if (!bundleId) { throw new Error("$wda.activate() requires bundleId"); }
        return this.request("POST", "/wda/apps/activate", { bundleId: bundleId }, { operation: "$wda.activate" });
      },
      close: function(bundleId) {
        bundleId = String(bundleId || this.bundleId || "");
        if (!bundleId) { throw new Error("$wda.close() requires bundleId"); }
        return this.request("POST", "/wda/apps/terminate", { bundleId: bundleId }, { operation: "$wda.close" });
      },
      terminate: function(bundleId) {
        bundleId = String(bundleId || this.bundleId || "");
        if (!bundleId) { throw new Error("$wda.terminate() requires bundleId"); }
        return this.request("POST", "/wda/apps/terminate", { bundleId: bundleId }, { operation: "$wda.terminate" });
      },
      launch: function(options) {
        options = typeof options === "string" ? { bundleId: options } : (options || {});
        options.bundleId = String(options.bundleId || this.bundleId || "");
        if (!options.bundleId) { throw new Error("$wda.launch() requires bundleId"); }
        return this.request("POST", "/wda/apps/launch", options, { operation: "$wda.launch" });
      },
      state: function(bundleId) {
        bundleId = String(bundleId || this.bundleId || "");
        if (!bundleId) { throw new Error("$wda.state() requires bundleId"); }
        return __toolaWDAValue(this.request("POST", "/wda/apps/state", { bundleId: bundleId }, { operation: "$wda.state" }));
      },
      status: function() {
        return this.request("GET", "/status", null, { session: false, operation: "$wda.status" });
      },
      source: function() {
        return __toolaWDAValue(this.request("GET", "/source", null, { operation: "$wda.source" }));
      },
      snapshot: function(options) {
        return __toolaWDAValue(this.request("GET", __toolaWDASnapshotPath(options), null, { operation: "$wda.snapshot" }));
      },
      screenshot: function(options) {
        var image = __toolaWDAValue(this.request("GET", "/screenshot", null, { operation: "$wda.screenshot" }));
        if (!options) { return image; }
        var x = Number(options.x || 0);
        var y = Number(options.y || 0);
        var width = Number(options.width || options.w || 0);
        var height = Number(options.height || options.h || 0);
        var scale = Number(options.scale || 1);
        return __toolaCropPNG(String(image || ""), x, y, width, height, scale);
      },
      tap: function(options) {
        return this.request("POST", "/wda/tap", options || {}, { operation: "$wda.tap" });
      },
      drag: function(options) {
        return this.request("POST", "/wda/dragfromtoforduration", __toolaWDADragOptions(options), { operation: "$wda.drag" });
      },
      swipe: function(options) {
        return this.drag(options || {});
      },
      input: function(options) {
        return this.request("POST", "/wda/keys", __toolaWDAInputOptions(options), { operation: "$wda.input" });
      },
      find: function(options, value) {
        var locator = __toolaWDALocator(options, value);
        var requestOptions = __toolaWDARequestOptionsFromLocator(options);
        var response = this.request("POST", "/element", locator, Object.assign({}, requestOptions, { operation: "$wda.find" }));
        var id = __toolaWDAElementId(response);
        return id ? __toolaWDAElement(id) : null;
      },
      waitUntilExists: function(options, value, waitOptions) {
        var locator = __toolaWDALocator(options, value);
        var config = typeof options === "object" && options !== null && typeof value !== "string" ? __toolaWDAWaitConfig(options) : __toolaWDAWaitConfig(waitOptions);
        return __toolaWDAWaitUntilExists(locator.using, locator.value, config, "$wda.waitUntilExists");
      },
      waitUntilExistsName: function(value, waitOptions) { return __toolaWDAWaitUntilExists("name", value, waitOptions, "$wda.waitUntilExistsName"); },
      waitUntilExistsId: function(value, waitOptions) { return __toolaWDAWaitUntilExists("id", value, waitOptions, "$wda.waitUntilExistsId"); },
      waitUntilExistsXPath: function(value, waitOptions) { return __toolaWDAWaitUntilExists("xpath", value, waitOptions, "$wda.waitUntilExistsXPath"); },
      findName: function(value, options) { return __toolaWDAFind("name", value, false, "$wda.findName", options); },
      findId: function(value, options) { return __toolaWDAFind("id", value, false, "$wda.findId", options); },
      findXPath: function(value, options) { return __toolaWDAFind("xpath", value, false, "$wda.findXPath", options); },
      findClassName: function(value, options) { return __toolaWDAFind("class name", value, false, "$wda.findClassName", options); },
      findPredicate: function(value, options) { return __toolaWDAFind("predicate string", value, false, "$wda.findPredicate", options); },
      findClassChain: function(value, options) { return __toolaWDAFind("class chain", value, false, "$wda.findClassChain", options); },
      findAll: function(options, value) {
        var locator = __toolaWDALocator(options, value);
        var requestOptions = __toolaWDARequestOptionsFromLocator(options);
        var response = this.request("POST", "/elements", locator, Object.assign({}, requestOptions, { operation: "$wda.findAll" }));
        var values = __toolaWDAValue(response) || [];
        return values.map(function(item) {
          return __toolaWDAElement(__toolaWDAElementId({ value: item }));
        }).filter(function(item) { return item !== null; });
      },
      findAllName: function(value, options) { return __toolaWDAFind("name", value, true, "$wda.findAllName", options); },
      findAllId: function(value, options) { return __toolaWDAFind("id", value, true, "$wda.findAllId", options); },
      findAllXPath: function(value, options) { return __toolaWDAFind("xpath", value, true, "$wda.findAllXPath", options); },
      findAllClassName: function(value, options) { return __toolaWDAFind("class name", value, true, "$wda.findAllClassName", options); },
      findAllPredicate: function(value, options) { return __toolaWDAFind("predicate string", value, true, "$wda.findAllPredicate", options); },
      findAllClassChain: function(value, options) { return __toolaWDAFind("class chain", value, true, "$wda.findAllClassChain", options); }
    };

    var $network = {
      proxy_settings: {}
    };
    """

    private static func javaScriptStringLiteral(_ value: String) -> String {
        guard
            let data = try? JSONSerialization.data(withJSONObject: [value]),
            let json = String(data: data, encoding: .utf8),
            json.count >= 2
        else {
            return "\"\""
        }
        return String(json.dropFirst().dropLast())
    }
}
