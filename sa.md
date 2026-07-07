手机端 JS 脚本自动化平台系统分析说明书

1. 项目概述

1.1 项目名称

手机端 JS 脚本自动化平台

暂定名称：SwiftBox / ScriptBox / MyJSBox

1.2 项目背景

目前手机端存在大量重复性操作，例如文本处理、剪贴板清洗、网络接口调用、图片处理、分享内容解析、快捷工具生成等。传统 App 往往功能固定，用户无法根据自己的需求自由扩展。

JSBox 类型的工具通过在手机端运行 JavaScript 脚本，并开放 iOS 原生能力，使用户可以用较少代码实现自动化工具、实用小组件和个人工作流。

本项目计划开发一个类似 JSBox 的 iOS 应用，支持用户在手机端编写、运行、管理 JavaScript 脚本，并通过统一的原生能力接口调用系统功能。

1.3 项目目标

本系统目标是构建一个可扩展的手机端脚本运行平台，主要实现以下能力：

1. 支持在 iOS 设备上编写和运行 JavaScript 脚本。
2. 提供剪贴板、网络请求、文件读写、弹窗 UI、分享等基础系统能力。
3. 提供脚本管理、编辑、运行、日志查看等功能。
4. 支持 URL Scheme、分享扩展、快捷指令等自动化入口。
5. 建立权限控制机制，保证脚本运行安全。
6. 后续可扩展脚本市场、插件系统、Widget、小组件等能力。

⸻

2. 用户分析

2.1 目标用户

本系统主要面向以下用户：

1. 有一定编程基础的 iOS 用户。
2. 需要手机端自动化工具的效率用户。
3. 喜欢用脚本处理文本、接口、图片、剪贴板的高级用户。
4. 开发者、学生、产品人员、技术爱好者。
5. 需要快速制作个人小工具的用户。

2.2 用户痛点

当前用户可能面临以下问题：

1. 手机端重复操作较多，缺少灵活自动化工具。
2. 快捷指令功能强，但复杂逻辑编写体验较弱。
3. 普通 App 功能固定，无法自由扩展。
4. 手机上调试接口、处理文本、生成工具不方便。
5. 现有脚本工具生态有限，用户希望拥有更自由的脚本平台。

2.3 使用场景

典型使用场景包括：

1. 清洗剪贴板文本。
2. 将网页链接解析成 Markdown 格式。
3. 调用 API 获取数据并展示。
4. 快速生成二维码、短链接或格式化文本。
5. 从分享面板接收内容并处理。
6. 编写个人小工具，例如记账、查词、翻译、图片压缩。
7. 通过 URL Scheme 或快捷指令快速运行脚本。
8. 将常用脚本放到桌面小组件或快捷入口中。

⸻

3. 需求分析

3.1 功能性需求

3.1.1 脚本运行模块

系统应支持用户运行 JavaScript 脚本。

基础功能包括：

1. 创建 JSContext。
2. 执行 JavaScript 代码。
3. 捕获运行错误。
4. 支持 console.log 输出。
5. 支持异步任务。
6. 支持脚本超时控制。
7. 支持基础模块加载。

示例 API：

console.log("Hello ScriptBox")
$ui.alert("Hello")
$clipboard.text = "Copied"

3.1.2 原生能力桥接模块

系统应将 iOS 原生能力封装为 JavaScript 可调用 API。

第一阶段建议支持：

$ui          用户界面
$http        网络请求
$clipboard   剪贴板
$file        文件读写
$storage     本地存储
$share       系统分享
$device      设备能力

第二阶段可扩展：

$photo       相册
$camera      相机
$notification 本地通知
$keychain    安全存储
$location    定位
$calendar    日历
$contacts    通讯录
$shortcut    快捷指令
$widget      小组件

3.1.3 UI 渲染模块

系统应允许脚本创建简单原生界面。

基础 UI 能力包括：

1. 弹窗。
2. Toast。
3. 输入框。
4. 按钮。
5. 列表。
6. 表单。
7. 简单页面渲染。

示例：

$ui.render({
  title: "工具",
  views: [
    {
      type: "button",
      props: {
        title: "复制文本"
      },
      events: {
        tapped: function () {
          $clipboard.text = "Hello"
          $ui.toast("已复制")
        }
      }
    }
  ]
})

3.1.4 脚本编辑模块

系统应提供手机端代码编辑功能。

基础功能包括：

1. 新建脚本。
2. 编辑脚本。
3. 删除脚本。
4. 重命名脚本。
5. 复制脚本。
6. 搜索脚本。
7. 语法高亮。
8. 自动缩进。
9. 运行按钮。
10. 错误提示。

进阶功能包括：

1. 自动补全。
2. API 文档提示。
3. 多文件项目。
4. 代码片段。
5. TypeScript 类型声明。
6. Git 或 iCloud 同步。

3.1.5 脚本管理模块

系统应支持脚本分类和管理。

功能包括：

1. 脚本列表。
2. 收藏脚本。
3. 最近运行。
4. 标签分类。
5. 脚本图标。
6. 脚本描述。
7. 脚本导入。
8. 脚本导出。
9. 脚本备份。
10. 脚本恢复。

脚本元信息示例：

{
  "name": "Clean Clipboard",
  "version": "1.0.0",
  "author": "User",
  "description": "清洗剪贴板文本",
  "entry": "main.js",
  "permissions": ["clipboard", "ui"]
}

3.1.6 自动化入口模块

系统应提供多种运行脚本的入口。

第一阶段建议支持：

1. App 内点击运行。
2. URL Scheme 运行。
3. 分享扩展运行。
4. 快捷指令运行。

示例：

scriptbox://run?name=clean_clipboard

后续可支持：

1. Widget 小组件。
2. App Shortcuts。
3. Siri 语音触发。
4. 通知触发。
5. 文件打开触发。

3.1.7 日志与调试模块

系统应提供基础调试能力。

功能包括：

1. console.log 日志查看。
2. 错误堆栈显示。
3. 运行时间统计。
4. 网络请求日志。
5. 权限调用日志。
6. 清空日志。
7. 导出日志。

后续可扩展：

1. 断点调试。
2. 单步执行。
3. 变量查看。
4. 调用栈查看。

3.1.8 权限控制模块

系统应对脚本调用敏感能力进行控制。

权限包括：

clipboard
network
file
photo
camera
location
contacts
calendar
notification
keychain

系统应支持：

1. 脚本声明权限。
2. 首次运行弹出授权确认。
3. 用户可随时关闭权限。
4. 高危权限二次确认。
5. 网络域名访问限制。
6. 文件访问范围限制。
7. 脚本来源标识。

权限提示示例：

脚本“上传联系人”请求以下权限：
- 读取通讯录
- 访问网络
- 读取本地文件
是否允许？

⸻

4. 非功能性需求

4.1 性能需求

1. 普通脚本启动时间应尽量控制在 1 秒以内。
2. UI 操作响应应保持流畅。
3. 单个脚本运行应支持超时限制，防止死循环。
4. 日志输出不能阻塞主线程。
5. 网络请求、文件操作等应异步执行。

4.2 安全需求

1. 脚本默认运行在沙盒环境中。
2. 脚本不能直接访问系统私有 API。
3. 脚本不能越权访问其他脚本的数据。
4. 高危 API 必须经过用户授权。
5. 远程脚本应默认禁止自动执行。
6. 第三方脚本导入时应显示权限声明。
7. 敏感数据应存储在 Keychain 或加密存储中。

4.3 可扩展性需求

1. 原生 API 应采用模块化设计。
2. 新增 API 不应影响已有脚本。
3. 脚本运行时应支持版本兼容。
4. 插件能力应逐步开放。
5. 后续可支持脚本市场和远程包管理。

4.4 易用性需求

1. 编辑器应适合手机屏幕操作。
2. 常用 API 应提供示例。
3. 错误信息应清晰可读。
4. 新用户应有模板脚本。
5. 运行入口应足够简单。

4.5 兼容性需求

1. 第一阶段优先支持 iOS。
2. 建议最低支持 iOS 15 或 iOS 16。
3. 后续可考虑 iPad 优化。
4. 部分能力需要根据系统版本降级处理。

⸻

5. 系统总体设计

5.1 系统架构

系统整体可分为以下层级：

表现层
- 首页
- 脚本列表
- 编辑器
- 控制台
- 设置页
业务层
- 脚本管理
- 权限管理
- 运行管理
- 日志管理
- 自动化入口管理
运行时层
- JavaScriptCore
- JSContext
- 模块加载器
- 异步任务调度
- 错误捕获
桥接层
- UI Bridge
- HTTP Bridge
- Clipboard Bridge
- File Bridge
- Storage Bridge
- Share Bridge
- Device Bridge
系统能力层
- UIKit / SwiftUI
- URLSession
- FileManager
- UserDefaults
- Keychain
- UserNotifications
- App Groups
- WidgetKit
- Shortcuts

5.2 核心模块划分

系统核心模块包括：

ScriptManager       脚本管理器
ScriptRuntime       脚本运行时
BridgeManager       原生桥接管理器
PermissionManager   权限管理器
LogManager          日志管理器
EditorManager       编辑器管理器
AutomationManager   自动化入口管理器
StorageManager      数据存储管理器

5.3 运行流程

脚本运行流程如下：

用户点击运行
    ↓
读取脚本文件
    ↓
解析 manifest 权限声明
    ↓
检查权限
    ↓
创建 JSContext
    ↓
注入原生 API
    ↓
执行 main.js
    ↓
捕获日志和错误
    ↓
返回运行结果

5.4 权限检查流程

脚本请求 API
    ↓
BridgeManager 拦截调用
    ↓
PermissionManager 检查权限
    ↓
如果未授权，弹出授权提示
    ↓
用户允许或拒绝
    ↓
允许则执行原生能力
    ↓
拒绝则返回错误

⸻

6. 数据设计

6.1 脚本数据结构

{
  "id": "script_001",
  "name": "Clean Clipboard",
  "icon": "scissors",
  "description": "清洗剪贴板文本",
  "version": "1.0.0",
  "author": "User",
  "entry": "main.js",
  "createdAt": "2026-07-01 10:00:00",
  "updatedAt": "2026-07-01 10:30:00",
  "permissions": ["clipboard", "ui"],
  "tags": ["文本", "剪贴板"],
  "favorite": true
}

6.2 脚本文件结构

/scripts
  /script_001
    manifest.json
    main.js
    README.md
    assets/
      icon.png

6.3 日志数据结构

{
  "id": "log_001",
  "scriptId": "script_001",
  "level": "info",
  "message": "脚本开始运行",
  "createdAt": "2026-07-01 10:00:01"
}

6.4 权限数据结构

{
  "scriptId": "script_001",
  "permissions": {
    "clipboard": "allowed",
    "network": "denied",
    "file": "allowed"
  }
}

⸻

7. API 设计

7.1 UI API

$ui.alert("提示内容")
$ui.toast("保存成功")
$ui.confirm({
  title: "确认",
  message: "是否继续？",
  success: function () {
    console.log("用户确认")
  }
})

7.2 剪贴板 API

$clipboard.text = "Hello"
const text = $clipboard.text

7.3 网络请求 API

const res = await $http.get("https://example.com")
const result = await $http.post({
  url: "https://example.com/api",
  body: {
    name: "test"
  }
})

7.4 文件 API

$file.write("test.txt", "hello")
const text = $file.read("test.txt")
$file.delete("test.txt")

7.5 本地存储 API

$storage.set("token", "abc")
const token = $storage.get("token")
$storage.remove("token")

7.6 分享 API

$share.sheet("Hello world")

⸻

8. 技术选型

8.1 iOS 客户端

建议技术栈：

Swift
SwiftUI / UIKit
JavaScriptCore
WKWebView
FileManager
URLSession
UserDefaults
Keychain
UserNotifications
App Groups
WidgetKit
App Intents / Shortcuts

8.2 编辑器

可选方案：

1. CodeMirror + WKWebView。
2. Monaco Editor + WKWebView。
3. 自研 TextView 编辑器。
4. 第三方 iOS 代码编辑组件。

第一版建议使用 CodeMirror，因为相对轻量，移动端适配更容易。

8.3 脚本引擎

建议使用：

JavaScriptCore

优点：

1. iOS 系统自带。
2. 与 Swift/Objective-C 交互方便。
3. 不需要额外引入大型 JS 引擎。
4. 适合 App 内嵌脚本运行。

⸻

9. 关键技术难点

9.1 JS 与 Swift 通信

需要设计稳定的 Bridge 层，让 JavaScript 可以调用 Swift 方法。

例如：

$ui.alert("Hello")

底层对应 Swift：

func alert(_ message: String) {
    // 调用原生弹窗
}

9.2 异步 Promise 封装

网络请求、相册选择、文件操作等都是异步任务，需要让 JS 侧可以使用：

const res = await $http.get(url)

这要求 Swift 层封装 Promise 或 callback 机制。

9.3 沙盒和权限控制

不能让脚本无限制访问系统能力。所有敏感 API 都必须经过权限系统拦截。

9.4 脚本生命周期管理

脚本可能运行时间过长、死循环、频繁输出日志，因此需要：

1. 超时控制。
2. 任务取消。
3. 内存释放。
4. JSContext 销毁。
5. UI 生命周期绑定。

9.5 App Store 审核风险

如果支持远程下载并执行代码，可能存在审核风险。第一版建议：

1. 用户本地创建脚本为主。
2. 禁止自动执行远程脚本。
3. 导入脚本前明确展示权限。
4. 不提供绕过系统限制的能力。
5. 不调用私有 API。

⸻

10. 系统界面设计

10.1 首页

首页展示：

1. 最近运行脚本。
2. 收藏脚本。
3. 新建脚本按钮。
4. 搜索入口。
5. 分类入口。

10.2 脚本列表页

功能包括：

1. 查看全部脚本。
2. 按标签筛选。
3. 搜索脚本。
4. 删除脚本。
5. 复制脚本。
6. 分享脚本。

10.3 编辑器页

功能包括：

1. 代码编辑。
2. 运行脚本。
3. 保存脚本。
4. 查看日志。
5. 查看 API 文档。
6. 设置脚本权限。

10.4 控制台页

显示：

1. console.log。
2. error。
3. warning。
4. 网络请求记录。
5. 运行耗时。

10.5 设置页

功能包括：

1. 主题设置。
2. 编辑器字体大小。
3. iCloud 同步设置。
4. 权限管理。
5. 数据备份。
6. 关于应用。

⸻

11. 开发计划

11.1 第一阶段：MVP

目标：实现基础脚本运行闭环。

功能包括：

1. 脚本列表。
2. 新建和编辑脚本。
3. JavaScriptCore 运行 JS。
4. console.log 输出。
5. $ui.alert。
6. $clipboard。
7. $http.get。
8. $storage。
9. 基础错误捕获。

11.2 第二阶段：工具化能力

目标：让用户能写实用小工具。

功能包括：

1. $ui.render。
2. $file。
3. $share。
4. URL Scheme。
5. 权限管理。
6. 脚本导入导出。
7. 模板脚本。

11.3 第三阶段：自动化能力

目标：接近 JSBox 使用体验。

功能包括：

1. 分享扩展。
2. 快捷指令。
3. Widget。
4. 本地通知。
5. 相册能力。
6. Keychain。
7. 脚本标签和收藏。
8. API 文档。

11.4 第四阶段：生态化能力

目标：建立脚本生态。

功能包括：

1. 脚本市场。
2. 远程脚本安装。
3. 版本管理。
4. 评分和收藏。
5. 作者主页。
6. 安全审核。
7. 插件系统。

⸻

12. 风险分析

12.1 技术风险

风险：JavaScriptCore 对现代 JS 特性支持有限。
应对：提供兼容层，限制首版语法范围，必要时引入 Babel 转译。

风险：异步调用封装复杂。
应对：先使用 callback，后续再完善 Promise 和 async/await。

风险：UI 渲染系统复杂。
应对：第一版只支持 alert、toast、button、list 等基础组件。

12.2 安全风险

风险：恶意脚本读取隐私数据并上传。
应对：权限声明、运行前提示、网络域名限制、敏感 API 二次确认。

风险：远程脚本自动执行。
应对：默认禁止远程自动执行，用户确认后才允许导入。

12.3 审核风险

风险：App Store 对动态代码执行较敏感。
应对：强调用户自定义自动化脚本，不提供绕过系统限制能力，不执行私有 API，不自动下载执行远程代码。

12.4 产品风险

风险：普通用户学习成本高。
应对：提供模板、示例、API 文档和可视化脚本生成器。

⸻

13. 可行性分析

13.1 技术可行性

iOS 提供 JavaScriptCore，可用于在 App 中执行 JavaScript。Swift 可以通过桥接方式向 JSContext 注入原生对象，因此本项目技术上可行。

13.2 经济可行性

项目初期可由个人或小团队完成 MVP。核心成本主要是开发时间，不需要大量服务器资源。若后续增加脚本市场和云同步，则需要后端服务支持。

13.3 操作可行性

目标用户具备一定脚本基础，能够接受代码编辑和 API 调用方式。通过模板脚本、文档和示例，可以降低使用门槛。

13.4 法规和平台可行性

项目需要遵守 iOS 沙盒机制和 App Store 审核规则。应避免提供绕过系统权限、动态执行远程恶意代码、访问私有 API 等能力。

⸻

14. MVP 功能清单

第一版建议只做以下功能：

1. 脚本列表
2. 新建脚本
3. 编辑脚本
4. 删除脚本
5. 运行脚本
6. console.log
7. 错误显示
8. $ui.alert
9. $ui.toast
10. $clipboard
11. $http.get
12. $http.post
13. $storage
14. 简单权限提示
15. 基础设置页

第一版不建议做：

1. 脚本市场
2. 复杂 UI 渲染
3. Widget
4. 断点调试
5. 多文件项目
6. Git 同步
7. 第三方插件系统
8. 完整包管理器

⸻

15. 总结

本系统本质上是一个运行在 iOS 上的 JavaScript 自动化平台。它通过 JavaScriptCore 执行用户脚本，通过 Swift Bridge 暴露 iOS 原生能力，并通过脚本编辑器、权限系统、日志系统和自动化入口形成完整产品闭环。

第一阶段应重点完成：

能写脚本
能运行脚本
能调用基础手机能力
能看到运行结果
能管理脚本

在 MVP 跑通后，再逐步扩展 UI 渲染、分享扩展、快捷指令、Widget、脚本市场等高级能力。

项目推荐技术路线：

Swift / SwiftUI + JavaScriptCore + CodeMirror + Native Bridge + Permission Manager

最终目标是打造一个类似 JSBox，但架构更现代、权限更清晰、扩展性更强的手机端脚本自动化平台。