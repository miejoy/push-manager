//
//  NotificationAppDelegate.swift
//  push-manager
//
//  Created by 黄磊 on 2025/12/3.
//

import Logger
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif



#if os(iOS)
open class NotificationAppDelegate: NSObject, UIApplicationDelegate { }
#elseif os(macOS)
open class NotificationAppDelegate: NSObject, NSApplicationDelegate { }
#endif


#if os(iOS)
extension NotificationAppDelegate {
    
    public func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        LogInfo("推送注册成功: deviceToken=\(deviceToken.map { String(format: "%02x", $0) }.joined())")
        PushManager.shared.registerNotificationsCallback(.success(deviceToken))
        PushManager.shared.deviceTokenUpdate?(deviceToken)
    }
    
    public func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        LogInfo("推送注册失败: \(error.localizedDescription)")
        PushManager.shared.registerNotificationsCallback(.failure(error))
    }
    
    public func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable : Any]) async -> UIBackgroundFetchResult {
        do {
            let result = try await PushManager.shared.didReceiveRemoteNotification(with: userInfo)
            return result ? .newData : .noData
        } catch {
            LogError("推送信息处理失败： \(error.localizedDescription)")
        }
        return .failed
    }
}

#elseif os(macOS)
extension NotificationAppDelegate {
    @MainActor
    public func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        LogInfo("推送注册成功: deviceToken=\(deviceToken.map { String(format: "%02x", $0) }.joined())")
        PushManager.shared.registerNotificationsCallback(.success(deviceToken))
        PushManager.shared.deviceTokenUpdate?(deviceToken)
    }

    @MainActor
    public func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        LogInfo("推送注册失败: \(error.localizedDescription)")
        PushManager.shared.registerNotificationsCallback(.failure(error))
    }

    @MainActor
    public func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String : Any]) {
        Task {
            do {
                try await PushManager.shared.didReceiveRemoteNotification(with: userInfo)
            } catch {
                LogError("推送信息处理失败： \(error.localizedDescription)")
            }
        }
    }
}
#endif
