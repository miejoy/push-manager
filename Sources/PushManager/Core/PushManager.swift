//
//  PushManager.swift
//
//
//  Created by 黄磊 on 2020-04-20.
//

import Foundation
import UserNotifications
import TriggerableAction
import Combine
import Logger
import DataFlow
import AutoConfig
import ViewFlow
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// 从 userInfo 中获取推送详情使用的key，获取到的结果一定是字符串
public let s_keyPushDetail = "pushDetail"

extension ConfigKey where Value == String {
    /// 推送 payload 中用于注入弹框内容的子字典 key，默认为 "injectAlert"
    public static let pushInjectAlertKey = ConfigKey<String>("push.injectAlertKey")
}

extension ConfigKey where Value == SceneId {
    /// 推送弹框默认显示的场景 ID，默认为 .main
    public static let pushDefaultSceneId = ConfigKey<SceneId>("push.defaultSceneId")
}

/// 注入弹框时从 pushDetail 中读取弹框内容使用的 key，默认为 "injectAlert"
let s_pushInjectAlertKey = Config.value(for: .pushInjectAlertKey, "injectAlert")
/// 推送弹框默认显示的场景 ID
let s_pushDefaultSceneId = Config.value(for: .pushDefaultSceneId, SceneId.main)

public final class PushManager : NSObject, UNUserNotificationCenterDelegate, Sendable {
    
    public enum HandleInAppNotification: Sendable {
        /// 静默推送，比如正在APP聊天，可以在contentDeliverHandler中处理
        case silent
        /// 弹出推送横幅
        case banner
        /// 播放声音
        case sound
        /// 弹出推送横幅并发出声音
        case bannerWithSound
        /// 更多内容推送，等待后台数据处理完成后再决定是否展示。
        /// 适用于同时携带 alert 和 content-available: 1 的推送——前台时会触发 willPresent，
        /// 同时后台会触发 didReceiveRemoteNotification 拉取数据。
        /// 通过 pushRecordId 将两者关联，等待 contentDeliverHandler 处理完毕后再回调展示选项。
        case waitMoreContentArrived(UNNotificationPresentationOptions)
        /// 注入一个弹框，点确定之后触发点击事件
        case injectAlert(UNNotificationPresentationOptions)
        /// 直接当做点击推送横幅处理，比如推送一个推荐弹框
        case treatAsClick(UNNotificationPresentationOptions)
    }
    
    /// 通知处理类
    struct NotificationHandler: Sendable {
        /// 通知类别
        let category : String
        /// 通知点击事件
        var clickActions : TriggerAsyncGroupAction<UNNotification>
        /// 应用内通知处理方式
        var inAppHandler : HandleInAppNotification?
        /// 更多内容推送处理
        var contentDeliverHandlers : TriggerAsyncGroupResultAction<String, Bool>?

#if os(iOS)
        /// 检查 ContentDeliverHandler 所需的环境配置，只执行一次
        @MainActor
        static let checkContentDeliverEnvironment: Void = {
            let selector = #selector(UIApplicationDelegate.application(_:didReceiveRemoteNotification:fetchCompletionHandler:))
            if UIApplication.shared.delegate?.responds(to: selector) ?? false {
                // 检查一下是否开启了远程推送后台模式
                var containRemoteNotification = false
                if let arr = Bundle.main.infoDictionary?["UIBackgroundModes"] as? [String] {
                    containRemoteNotification = arr.contains("remote-notification")
                }
                if !containRemoteNotification {
                    LogFault("ContentDeliverHandler need add remote-notification in UIBackgroundModes")
                }
            } else {
                // 未实现对应后台接受推送方法，将直接报致命错误
                fatalError("ContentDeliverHandler need AppDelegate to implement application(_,didReceiveRemoteNotification,fetchCompletionHandler)")
            }
        }()
#endif
        
        init(category: String) {
            self.category = category
            self.clickActions = TriggerAsyncGroupAction<UNNotification>()
            self.inAppHandler = nil
            self.contentDeliverHandlers = nil
        }
        
        @MainActor
        mutating func addContentDeliverHandler<T:TriggerableAsyncResultAction, Q:Decodable>(_ handler: T) where T.TriggerData == Q, T.ResultData == Bool {
#if os(iOS)
            _ = Self.checkContentDeliverEnvironment
#endif
            if contentDeliverHandlers == nil {
                contentDeliverHandlers = .init()
            }
            contentDeliverHandlers?.add(handler.prepend(converter: ContentDeliverConvert<Q>()))
        }
    }
    
    public static let shared = PushManager()
    
    final class Storage: @unchecked Sendable {
        /// 注册远程通知回调（内部使用）
        var registerNotificationsCallback: (_ result: Result<Data, Error>) -> Void = { _ in }
        /// deviceToken 更新回调
        var deviceTokenUpdate: ((_ deviceToken: Data) -> Void)? = nil
        
        /// 保存所有通知处理类
        var dicNotificationHandlers = [String:NotificationHandler]()
        /// 保存所有更多内容完成时需要执行的回调
        var dicMoreContentCompletionHandler = [Int:(Bool) -> Void]()
        /// 从推送或设置界面打开APP内部推送设置界面
        var openSettingBlock : ((UNNotification?) -> Void)?
        /// 默认APP内收到推送处理
        var defaultInAppNotificationHandle : HandleInAppNotification = .banner
    }
    
    let storage: Storage = .init()
    
    /// 注册远程通知回调（内部使用）
    var registerNotificationsCallback: (_ result: Result<Data, Error>) -> Void {
        get { DispatchQueue.syncOnPushQueue { storage.registerNotificationsCallback } }
        set { DispatchQueue.syncOnPushQueue { storage.registerNotificationsCallback = newValue } }
    }

    /// deviceToken 更新时回调，可在此处理 token 上报等业务逻辑
    public var deviceTokenUpdate: ((_ deviceToken: Data) -> Void)? {
        get { DispatchQueue.syncOnPushQueue { storage.deviceTokenUpdate } }
        set { DispatchQueue.syncOnPushQueue { storage.deviceTokenUpdate = newValue } }
    }
    
    /// 保存所有通知处理类
    var dicNotificationHandlers: [String:NotificationHandler] {
        get { DispatchQueue.syncOnPushQueue { storage.dicNotificationHandlers } }
        set { DispatchQueue.syncOnPushQueue { storage.dicNotificationHandlers = newValue } }
    }
    /// 保存所有更多内容完成时需要执行的回调
    var dicMoreContentCompletionHandler: [Int:(Bool) -> Void] {
        get { DispatchQueue.syncOnPushQueue { storage.dicMoreContentCompletionHandler } }
        set { DispatchQueue.syncOnPushQueue { storage.dicMoreContentCompletionHandler = newValue } }
    }
    /// 从推送或设置界面打开APP内部推送设置界面
    var openSettingBlock : ((UNNotification?) -> Void)? {
        get { DispatchQueue.syncOnPushQueue { storage.openSettingBlock } }
        set { DispatchQueue.syncOnPushQueue { storage.openSettingBlock = newValue } }
    }
    /// 默认APP内收到推送处理
    public var defaultInAppNotificationHandle : HandleInAppNotification {
        get { DispatchQueue.syncOnPushQueue { storage.defaultInAppNotificationHandle } }
        set { DispatchQueue.syncOnPushQueue { storage.defaultInAppNotificationHandle = newValue } }
    }
    
    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }
    
    // MARK: - Request & Register
    
    @MainActor
    public func requestAuthorizationAndRegisterForRemoteNotifications(_ options: UNAuthorizationOptions = [.badge, .sound, .alert]) async throws -> Data {
        LogInfo("PushManager: 请求推送权限")
        try await UNUserNotificationCenter.current().requestAuthorization(options: options)
        return try await registerForRemoteNotifications()
    }
    
    /// 请求推送权限，正确情况先调用这个，再调用 registerForRemoteNotifications
    @MainActor
    public func requestAuthorization(options: UNAuthorizationOptions = [.badge, .sound, .alert]) async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: options)
    }
    
    @MainActor
    @discardableResult
    public func registerForRemoteNotifications() async throws -> Data {
#if os(iOS)
        _ = Self.checkNotificationAppDelegate
        UIApplication.shared.registerForRemoteNotifications()
#elseif os(macOS)
        _ = Self.checkNotificationAppDelegate
        NSApplication.shared.registerForRemoteNotifications()
#endif
        return try await withCheckedThrowingContinuation { continuation in
            self.registerNotificationsCallback = { result in
                continuation.resume(with: result)
            }
        }
    }

#if os(iOS)
    /// 检查 AppDelegate 是否继承 NotificationAppDelegate，只执行一次
    @MainActor
    static let checkNotificationAppDelegate: Void = {
        guard UIApplication.shared.delegate is NotificationAppDelegate else {
            LogFault("PushManager: AppDelegate 未继承 NotificationAppDelegate，deviceToken 回调将无法触发")
            return
        }
    }()
#elseif os(macOS)
    /// 检查 AppDelegate 是否继承 NotificationAppDelegate，只执行一次
    @MainActor
    static let checkNotificationAppDelegate: Void = {
        guard NSApplication.shared.delegate is NotificationAppDelegate else {
            LogFault("PushManager: AppDelegate 未继承 NotificationAppDelegate，deviceToken 回调将无法触发")
            return
        }
    }()
#endif
    
    // MARK: - Register
    
    func autoRegister() {
        // 注册默认点击推送弹窗
        //        self.register(on: "alert", clickAction: ClickShowAlert())
    }
    
    // MARK: -Register
    
    /// 注册通知处理事件
    /// @param category 推送分类
    /// @param inAppHandler 应用内收到推送处理方式
    @MainActor
    public func register(
        on category: String,
        inAppHandler: HandleInAppNotification? = nil
    ) {
        register(on: category, inAppHandler: inAppHandler, contentDeliverBlock: (@Sendable (_ detail: String) async throws -> Bool)?.none)
    }
    
    
    /// 注册通知处理事件
    /// @param category 推送分类
    /// @param inAppHandler 应用内收到推送处理方式
    /// @param contentDeliverBlock 有更多内容的推送处理方式，必须开启remote-notification，会在 didReceiveRemoteNotification 中使用
    @MainActor
    public func register<D:Decodable>(
        on category: String,
        inAppHandler: HandleInAppNotification? = nil,
        contentDeliverBlock: (@Sendable (_ detail: D) async throws -> Bool)? = nil
    ) {
        var handler = dicNotificationHandlers[category] ?? NotificationHandler(category: category)
        if let aHandler = inAppHandler {
            handler.inAppHandler = aHandler
        }
        if let contentDeliverBlock = contentDeliverBlock {
            handler.addContentDeliverHandler(ContentDeliverHandler(contentDeliverBlock))
        }
        dicNotificationHandlers[category] = handler
    }
    
    // MARK: -Register Action
    
    /// 注册通知处理可解码事件
    /// @param category 推送分类
    /// @param clickAction 点击推送执行事件
    /// @param inAppHandler 应用内收到推送处理方式
    @MainActor
    public func registerAction<T:TriggerableAsyncAction>(
        on category: String,
        clickAction: T,
        inAppHandler: HandleInAppNotification? = nil
    ) where T.TriggerData : Decodable {
        let clickActionWrapper = clickAction.prepend(converter: NotificationConvert())
        registerAction(on: category, clickAction: clickActionWrapper, inAppHandler: inAppHandler)
    }
    
    /// 注册通知处理可解码事件
    /// @param category 推送分类
    /// @param clickAction 点击推送执行事件
    /// @param inAppHandler 应用内收到推送处理方式
    /// @param contentDeliverBlock 有更多内容的推送处理方式，必须开启remote-notification，会在 didReceiveRemoteNotification 中使用
    @MainActor
    public func registerAction<T:TriggerableAsyncAction, D: Decodable>(
        on category: String,
        clickAction: T,
        inAppHandler: HandleInAppNotification? = nil,
        contentDeliverBlock: @Sendable @escaping (_ detail: D) async throws -> Bool
    ) where T.TriggerData : Decodable {
        registerAction(on: category, clickAction: clickAction, inAppHandler: inAppHandler, contentDeliverHandler: ContentDeliverHandler(contentDeliverBlock))
    }
    
    /// 注册通知处理可解码事件
    /// @param category 推送分类
    /// @param clickAction 点击推送执行事件
    /// @param inAppHandler 应用内收到推送处理方式
    /// @param contentDeliverHandler 有更多内容的推送处理方式，必须开启remote-notification，会在 didReceiveRemoteNotification 中使用
    @MainActor
    public func registerAction<T:TriggerableAsyncAction, P:TriggerableAsyncResultAction, Q:Decodable>(
        on category: String,
        clickAction: T,
        inAppHandler: HandleInAppNotification? = nil,
        contentDeliverHandler: P
    ) where T.TriggerData : Decodable, P.TriggerData == Q, P.ResultData == Bool {
        let clickActionWrapper = clickAction.prepend(converter: NotificationConvert())
        registerAction(on: category, clickAction: clickActionWrapper, inAppHandler: inAppHandler, contentDeliverHandler: contentDeliverHandler)
    }
    

    /// 注册通知处理事件
    /// @param category 推送分类
    /// @param clickAction 点击推送执行事件
    /// @param inAppHandler 应用内收到推送处理方式
    @MainActor
    public func registerAction<T:TriggerableAsyncAction>(
        on category: String,
        clickAction: T,
        inAppHandler: HandleInAppNotification? = nil
    ) where T.TriggerData == UNNotification {
        LogInfo("PushManager: register action on category [\(category)]")
        var handler = dicNotificationHandlers[category] ?? NotificationHandler(category: category)
        handler.clickActions.add(clickAction)
        if let aHandler = inAppHandler {
            handler.inAppHandler = aHandler
        }
        dicNotificationHandlers[category] = handler
    }
    
    /// 注册通知处理事件
    /// @param category 推送分类
    /// @param clickAction 点击推送执行事件
    /// @param inAppHandler 应用内收到推送处理方式
    /// @param contentDeliverBlock 有更多内容的推送处理方式，必须开启remote-notification，会在 didReceiveRemoteNotification 中使用
    @MainActor
    public func registerAction<T:TriggerableAsyncAction, D: Decodable>(
        on category: String,
        clickAction: T,
        inAppHandler: HandleInAppNotification? = nil,
        contentDeliverBlock: @Sendable @escaping (_ detail: D) async throws -> Bool
    ) where T.TriggerData == UNNotification {
        registerAction(on: category, clickAction: clickAction, inAppHandler: inAppHandler, contentDeliverHandler: ContentDeliverHandler(contentDeliverBlock))
    }

    /// 注册通知处理事件
    /// @param category 推送分类
    /// @param clickAction 点击推送执行事件
    /// @param inAppHandler 应用内收到推送处理方式
    /// @param contentDeliverHandler 有更多内容的推送处理方式，必须开启remote-notification，会在 didReceiveRemoteNotification 中使用
    @MainActor
    public func registerAction<T:TriggerableAsyncAction, P:TriggerableAsyncResultAction, Q:Decodable>(
        on category: String,
        clickAction: T,
        inAppHandler: HandleInAppNotification? = nil,
        contentDeliverHandler: P
    ) where T.TriggerData == UNNotification, P.TriggerData == Q, P.ResultData == Bool {
        var handler = dicNotificationHandlers[category] ?? NotificationHandler(category: category)
        
        handler.clickActions.add(clickAction)
        if let aHandler = inAppHandler {
            handler.inAppHandler = aHandler
        }
        handler.addContentDeliverHandler(contentDeliverHandler)
        dicNotificationHandlers[category] = handler
    }

    // MARK: -Register OpenNotificationSetting

    /// 注册打开APP推送设置回调
    @MainActor
    public func registerOpen(notificationSettingBlock: @escaping (UNNotification?) -> Void) {
        self.openSettingBlock = notificationSettingBlock
        UNUserNotificationCenter.current().requestAuthorization(options: .providesAppNotificationSettings) { (_, _) in }
    }
    
    
    // MARK: - Unregister
    
    /// 注销对应分类的所有事件
    public func unregisterAction(on category: String) {
        LogInfo("PushManager: unregister action on category [\(category)]")
        dicNotificationHandlers.removeValue(forKey: category)
    }
    
    // MARK: - Clear
    
    /// 清除所有通知
    @MainActor
    public func clearAllDeliveredNotifications() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
    
    /// 清除对应类别的通知
    @MainActor
    public func clearNotification(of category: String) {
        UNUserNotificationCenter.current().getDeliveredNotifications { (arrNotification) in
            var arrIds = [String]()
            for aNotification in arrNotification {
                if aNotification.request.content.categoryIdentifier == category {
                    arrIds.append(aNotification.request.identifier)
                }
            }
            if !arrIds.isEmpty {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: arrIds)
            }
        }
    }
    

    // MARK: - Private

    // 处理这个推送
    func clickThis(notification: UNNotification) async {
        let category = notification.request.content.categoryIdentifier
        LogInfo("PushManager: click notification on category [\(category)]")
        guard let handler = dicNotificationHandlers[category] else {
            LogDebug("PushManager: no handler registered for category [\(category)]")
            return
        }
        let notify = notification
        do {
            try await handler.clickActions.trigger(with: notify)
        } catch {
            LogError("Click notification and trigger failed with error: \(error)")
        }
    }


    // MARK: - UNUserNotificationCenterDelegate
    
    /// 仅APP在前台时调用（前台 非静默通知必调、后台 不调、未启动 不调）
    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let category = notification.request.content.categoryIdentifier
        LogInfo("PushManager: willPresent notification on category [\(category)]")
        var options : UNNotificationPresentationOptions
        var handleInApp : HandleInAppNotification
        if let handler = dicNotificationHandlers[category],
            let aHandleInApp = handler.inAppHandler {
            handleInApp = aHandleInApp
        } else {
            handleInApp = self.defaultInAppNotificationHandle
        }
        
        switch handleInApp {
        case .silent:
            return []
        case .banner:
            options = .banner
        case .sound:
            options = .sound
        case .bannerWithSound:
            options = [.banner, .sound]
        case .waitMoreContentArrived(let aOption):
            options = aOption
            if let aps = notification.request.content.userInfo["aps"] as? [String:Any],
                let contentAvailable = aps["content-available"] as? Int,
                contentAvailable == 1,
                let pushRecordId = notification.request.content.userInfo["pushRecordId"] as? Int {
                // 保存推送展示处理，等待更多内容获取到
                let result = await withCheckedContinuation { continuation in
                    self.dicMoreContentCompletionHandler[pushRecordId] = { result in
                        continuation.resume(returning: result)
                    }
                }
                if !result {
                    // 失败，没有任何表现
                    options = []
                }
            }
            return options
        case .injectAlert(let aOptions):
            options = aOptions
            if let handler = dicNotificationHandlers[category] {
                Task {
                    // 另起一个任务插入弹框
                    let injectAlert = ShowAlertAction(on: s_pushDefaultSceneId, alertKey: s_pushInjectAlertKey, handler.clickActions.eraseToAny())
                    do {
                        try await injectAlert.trigger(with: notification)
                    } catch {
                        LogError("Trigger alert failed with error: \(error)")
                    }
                }
            }
        case .treatAsClick(let aOptions):
            options = aOptions
            Task {
                // 另起一个任务模拟点击通知
                await clickThis(notification: notification)
            }
        }
        return options
    }

    /// 只有在用户点击通知横幅时才会调用，静默通知无展示，只有展示的才有点击（前台点击 必调、后台点击 必调、未启动 必调 先触发 Launching）
    @MainActor
    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == UNNotificationDismissActionIdentifier {
            // 这里用户忽略的直接跳过
            LogDebug("PushManager: user dismissed notification on category [\(response.notification.request.content.categoryIdentifier)]")
            return
        }
        LogInfo("PushManager: didReceive response on category [\(response.notification.request.content.categoryIdentifier)]")
        await clickThis(notification: response.notification)
        // 清除一些已处理的推送
        self.clearAllDeliveredNotifications()
    }

    /// 从设置或推送中点击打开推送设置时调用
    public func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        if let block = self.openSettingBlock {
            block(notification)
        }
    }
    
    // MARK: - Fetch PushDetail
    
    /// 收到静默推送内容
    /// 需要从 application(_, didReceiveRemoteNotification:, fetchCompletionHandler:) 中调用
    /// 需要在 UIBackgroundModes 中添加 remote-notification
    /// 推送必须是 aps.content-available 设置为 1。 这种一般是后台静默推送过来，然后客户端更新缓存或者再去拉数据
    @MainActor @discardableResult
    public func didReceiveRemoteNotification(with userInfo: [AnyHashable:Any]) async throws -> Bool {
        // 读取 category
        guard let category = userInfo["category"] as? String,
            let pushRecordId = userInfo["pushRecordId"] as? Int,
            let pushDetail = userInfo["pushDetail"] as? String else {
                // 无效的 更多内容推送
                LogNotice("Incorrect notification format \(userInfo)")
                return false
        }
        guard let handler = dicNotificationHandlers[category],
            let contentDeliverHandler = handler.contentDeliverHandlers else {
                // 未注册相关 contentDeliverHandler 的处理
                LogNotice("The contentDeliverHandler not register on category { \(category) }")
                return false
        }
                
        do {
            let result = try await contentDeliverHandler.trigger(with: pushDetail).first { $0 } ?? false
            if let aCompletion = dicMoreContentCompletionHandler[pushRecordId] {
                aCompletion(result)
                dicMoreContentCompletionHandler.removeValue(forKey: pushRecordId)
            }
            return result
        } catch {
            LogError("Process push[\(pushDetail)] failed with error: \(error)")
            throw error
        }
    }
}


// MARK: - Extension

extension UNNotificationContent {

    static func generateWith(notification: [AnyHashable:Any]) -> UNNotificationContent? {

        guard let aps = notification["aps"] as? [String:Any],
            let alert = aps["alert"] as? [String:Any] else {
                return nil
        }

        let content = UNMutableNotificationContent()

        content.categoryIdentifier = aps["category"] as? String ?? ""
        content.threadIdentifier = aps["thread-id"] as? String ?? ""
        content.title = alert.localizedUserNotificationString(forKey: "title") ?? ""
        content.subtitle = alert["subtitle"] as? String ?? ""
        content.body = alert.localizedUserNotificationString(forKey: "") ?? (alert["body"] as? String) ?? ""
        content.userInfo = notification
        if let interruptionLevelRaw = aps["interruption-level"] as? UInt,
           let interruptionLevel = UNNotificationInterruptionLevel(rawValue: interruptionLevelRaw) {
            content.interruptionLevel = interruptionLevel
        }
        if let badge = aps["badge"] as? Int {
            content.badge = NSNumber(value: badge)
        }
        if let soundAny = aps["sound"] {
            if let soundString = soundAny as? String {
                content.sound = UNNotificationSound(named: UNNotificationSoundName(soundString))
            } else if let soundDic = soundAny as? [String:Any] {
                if let critical = soundDic["critical"] as? Int,
                    let name = soundDic["name"] as? String {
                    if critical == 1 {
                        if let volume = soundDic["volume"] as? Float {
                            content.sound = UNNotificationSound.criticalSoundNamed(UNNotificationSoundName(rawValue: name), withAudioVolume: volume)
                        } else {
                            content.sound = UNNotificationSound.criticalSoundNamed(UNNotificationSoundName(rawValue: name))
                        }
                    } else {
                        content.sound = UNNotificationSound(named: UNNotificationSoundName(name))
                    }
                }
            }
        }

        return content
    }

}

extension Dictionary where Key == String {

    func localizedUserNotificationString(forKey: String) -> String? {

        let keyForlocKey = forKey + "-loc-key"
        if let locKey = self[keyForlocKey] as? String {
            let keyForLocArgs = forKey + "-loc-args"
            let arguments = self[keyForLocArgs] as? [Any]
            return NSString.localizedUserNotificationString(forKey: locKey, arguments: arguments)
        }

        return self[forKey] as? String
    }
}


extension DispatchQueue {
    static let pushQueueDispatchSpecificKey: DispatchSpecificKey<String> = .init()
    /// 推送队列
    static let pushQueue: DispatchQueue = {
        let queue = DispatchQueue(label: "com.miejoy.push_queue")
        queue.setSpecific(key: pushQueueDispatchSpecificKey, value: queue.label)
        return queue
    }()
    
    /// 同步在推送队列执行
    public static func syncOnPushQueue<T>(execute work: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: Self.pushQueueDispatchSpecificKey) == Self.pushQueue.label {
            return try work()
        }
        return try Self.pushQueue.sync(execute: work)
    }
}

extension UNNotification: @unchecked @retroactive Sendable { }
extension UNUserNotificationCenter: @unchecked @retroactive Sendable { }
extension UNNotificationResponse: @unchecked @retroactive Sendable { }
