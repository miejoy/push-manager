# PushManager

PushManager 是使用 TriggerableAction 的推送通知管理模块，提供推送权限申请、通知处理注册、点击事件分发、后台数据处理等功能。

[![License](https://img.shields.io/badge/license-MIT-brightgreen.svg)](LICENSE)
[![Swift](https://img.shields.io/badge/swift-6.2-brightgreen.svg)](https://swift.org)

## 依赖

- iOS 17.0+ / macOS 14.0+
- Xcode 26.0+
- Swift 6.2+

## 简介

### 该模块包含如下内容：

- **核心管理**（`PushManager`）：
  - 单例 `PushManager.shared`，实现 `UNUserNotificationCenterDelegate`
  - 请求推送权限并注册远程通知
  - 按通知分类（category）注册点击事件和应用内处理方式
  - 支持后台数据拉取（`content-available: 1` + alert 的推送）

- **应用内通知处理方式**（`HandleInAppNotification`）：
  - `.silent`：静默处理，不展示通知横幅
  - `.banner`：弹出推送横幅
  - `.sound`：播放声音
  - `.bannerWithSound`：横幅 + 声音
  - `.waitMoreContentArrived`：等待后台数据处理完成后再决定展示选项（适用于同时携带 alert 和 `content-available: 1` 的推送）
  - `.injectAlert`：注入弹框，点击确定后触发点击事件
  - `.treatAsClick`：直接当作点击横幅处理

- **点击动作**（ClickAction）：
  - `OpenUrlAction`：点击通知后打开指定 URL
  - `ShowAlertAction`：点击通知后显示弹框，支持从 `pushDetail` 读取标题和消息
  - `ShowPageAction`：点击通知后跳转到指定页面
  - `ExecuteBlockAction`：点击通知后执行自定义 async 闭包

- **内容推送处理**：
  - `ContentDeliverHandler`：处理 `content-available` 后台推送数据
  - `NotificationConvert`：从通知 `userInfo` 中解析 `pushDetail` 字段

- **AppDelegate 基类**（`NotificationAppDelegate`）：
  - 封装 iOS/macOS 的远程通知注册回调
  - 封装后台推送数据处理

- **可配置项**（AutoConfig）：
  - `pushInjectAlertKey`：`injectAlert` 从 `pushDetail` 读取内容的子字典 key，默认 `"injectAlert"`
  - `pushDefaultSceneId`：弹框默认显示的场景 ID，默认 `.main`

## 安装

### [Swift Package Manager](https://github.com/apple/swift-package-manager)

在项目中的 Package.swift 文件添加如下依赖:

```swift
dependencies: [
    .package(url: "https://github.com/miejoy/push-manager.git", branch: "main"),
]
```

## 使用

### 前置条件

继承 `NotificationAppDelegate` 作为 AppDelegate：

```swift
// iOS AppDelegate
import PushManager

@main
class AppDelegate: NotificationAppDelegate {
}
```

### 请求推送权限并注册

```swift
import PushManager

// 请求权限并注册远程通知，返回 deviceToken
let deviceToken = try await PushManager.shared.requestAuthorizationAndRegisterForRemoteNotifications()
```

### 注册通知点击事件

```swift
import PushManager

// 注册打开 URL 的点击事件
PushManager.shared.registerAction(
    on: "news",
    clickAction: OpenUrlAction(),
    inAppHandler: .banner
)

// 注册自定义点击事件（从 pushDetail 解析数据）
struct NewsDetail: Decodable {
    let id: Int
    let title: String
}

PushManager.shared.registerAction(
    on: "news",
    clickAction: ExecuteBlockAction { notification in
        // 处理点击事件
    },
    inAppHandler: .bannerWithSound
)
```

### 注册跳转页面

```swift
import PushManager
import PresentFlow

// 定义可展示的页面
struct NewsDetailView: View, PushPresentableView {
    static var pushCategory = "news"
    let initData: NewsDetail

    static func makeInitData(_ data: Data?) -> NewsDetail? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(NewsDetail.self, from: data)
    }

    var body: some View { ... }
}

// 注册
PushManager.shared.registerShowPage(type: NewsDetailView.self, on: .main, inAppHandler: .banner)
```

### 注册后台数据处理

```swift
import PushManager

// 适用于同时携带 alert 和 content-available: 1 的推送
// 需要在 UIBackgroundModes 中添加 remote-notification
PushManager.shared.register(
    on: "chat",
    inAppHandler: .waitMoreContentArrived([.banner, .sound]),
    contentDeliverBlock: { (detail: ChatMessage) async throws -> Bool in
        // 处理后台推送数据，返回 true 表示有新数据
        return true
    }
)
```

### 注册推送设置入口

```swift
import PushManager

PushManager.shared.registerOpen { notification in
    // 从推送或系统设置跳转到 APP 内推送设置页面
}
```

### 可配置项

通过 `UserConfig` 自定义配置：

```swift
import AutoConfig
import PushManager

class UserConfig: ConfigProtocol {
    static let configs: [ConfigPair] = [
        // 自定义 injectAlert 从 pushDetail 读取内容的 key
        .make(.pushInjectAlertKey, "myAlertKey"),
        // 自定义弹框默认显示的场景 ID
        .make(.pushDefaultSceneId, SceneId.custom("myScene")),
    ]
}
```

## 推送 Payload 格式

### 标准点击推送

```json
{
    "aps": {
        "alert": { "title": "标题", "body": "内容" },
        "category": "news",
        "sound": "default"
    },
    "pushDetail": "{\"id\": 1, \"title\": \"新闻标题\"}"
}
```

### injectAlert 弹框推送

```json
{
    "aps": {
        "alert": { "title": "标题", "body": "内容" },
        "category": "promotion"
    },
    "pushDetail": "{\"injectAlert\": {\"title\": \"活动标题\", \"message\": \"活动内容\", \"cancel\": \"取消\", \"confirm\": \"查看\"}}"
}
```

### 后台数据推送（content-available）

```json
{
    "aps": {
        "alert": { "title": "新消息", "body": "你有一条新消息" },
        "category": "chat",
        "content-available": 1,
        "sound": "default"
    },
    "pushRecordId": 12345,
    "pushDetail": "{\"messageId\": 100}"
}
```

## 作者

Raymond.huang: raymond0huang@gmail.com

## License

PushManager is available under the MIT license. See the LICENSE file for more info.
