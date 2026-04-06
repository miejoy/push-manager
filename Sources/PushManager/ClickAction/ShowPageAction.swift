//
//  ClickShowPage.swift
//  
//
//  Created by 黄磊 on 2020-04-18.
//

import Foundation
import UserNotifications
import TriggerableAction
import PresentFlow
import DataFlow
import ViewFlow
import Logger

/// 点击通知以显示界面
public struct ShowPageAction<ViewController: PushPresentableView>: TriggerableAsyncAction {
    
    public let sceneId: SceneId?
    
    public init(on sceneId: SceneId? = nil) {
        self.sceneId = sceneId
    }
        
    public func trigger(with data: UNNotification) async {
        let aData = (data.request.content.userInfo[s_keyPushDetail] as? String)?.data(using: .utf8)
        if let initData = ViewController.makeInitData(aData) {
            await Store<PresentState>.shared(on: sceneId ?? .main).present(ViewController.self, initData)
        } else {
            LogError("ShowPageAction: makeInitData 返回 nil，无法展示页面，category=\(data.request.content.categoryIdentifier)")
        }
    }
}

public protocol PushPresentableView : PresentableView & Sendable {
    
    nonisolated static var pushCategory : String { get }
    
    nonisolated static func makeInitData(_ data: Data?) -> InitData?
}

public extension PushPresentableView where InitData == Void {
    static func makeInitData(_ data: Data?) -> InitData? {
        return ()
    }
}

public extension PushPresentableView where InitData == String {
    static func makeInitData(_ data: Data?) -> InitData? {
        if let data = data {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }
}

public extension PushPresentableView where InitData: Decodable {
    static func makeInitData(_ data: Data?) -> InitData? {
        if let data = data {
            if InitData.self == String.self {
                return String(data: data, encoding: .utf8) as? InitData
            }
            return try? JSONDecoder().decode(InitData.self, from: data)
        }
        return nil
    }
}

extension PushManager {
    
    public func registerShowPage<T:PushPresentableView>(type: T.Type, on sceneId: SceneId, inAppHandler: HandleInAppNotification? = nil) {
        let category = T.pushCategory
        let clickAction = ShowPageAction<T>(on: sceneId)
        var handler = dicNotificationHandlers[category] ?? NotificationHandler(category: category)
        handler.clickActions.add(clickAction)
        if let aHandler = inAppHandler {
            handler.inAppHandler = aHandler
        }
        dicNotificationHandlers[category] = handler
    }
}

