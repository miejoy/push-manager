//
//  ClickShowAlert.swift
//  
//
//  Created by 黄磊 on 2020-04-18.
//

import Foundation
import TriggerableAction
import UserNotifications
import AlertFlow
import DataFlow
import ViewFlow

let s_keyTitle = "title"
let s_keyMessage = "message"
let s_keyCancel = "cancel"
let s_keyConfirm = "confirm"

/// 点击通知以显示弹窗
public struct ShowAlertAction: TriggerableAsyncAction {
    enum AlertClickResult: AlertResult {
        case cancel
        case confirm
    }
    
    public let sceneId: SceneId?
    /// 从 pushDetail 中读取弹框内容的子字典 key，为 nil 时直接从根字典读取
    public let alertKey: String?
    public var confirmTrigger: AnyAsyncTriggerAction<UNNotification>?
    
    public init(on sceneId: SceneId? = nil, alertKey: String? = nil, _ confirmTrigger: AnyAsyncTriggerAction<UNNotification>? = nil) {
        self.sceneId = sceneId
        self.alertKey = alertKey
        self.confirmTrigger = confirmTrigger
    }
    
    public func trigger(with data: UNNotification) async throws {
        
        // 优先使用 pushDetail 中的文案
        var userInfo = data.request.content.userInfo
        var dic = [String: Any]()
        if let aString = userInfo[s_keyPushDetail] as? String,
            let aData = aString.data(using: .utf8),
            let aAnyDic = try? JSONSerialization.jsonObject(with: aData, options: .fragmentsAllowed),
            let aDic = aAnyDic as? [String: Any] {
            // 优先从 alertKey 子字典读取弹框内容
            if let alertKey = alertKey, let alertDic = aDic[alertKey] as? [String: Any] {
                dic = alertDic
            } else {
                dic = aDic
            }
            userInfo[s_keyPushDetail] = aDic
        }
        let title = dic.localizedString(forKey: s_keyTitle) ?? data.request.content.title
        let message = dic.localizedString(forKey: s_keyMessage) ?? (userInfo[s_keyPushDetail] as? String) ?? data.request.content.body
        let cancel = dic.localizedString(forKey: s_keyCancel) ?? (confirmTrigger != nil ? "Cancel".localized : "OK".localized)

        var buttons: [AlertResultButtonInfo<AlertClickResult>] = []
        buttons.append(.cancelButton(with: cancel))
        
        var useConfirmTrigger = confirmTrigger
        if useConfirmTrigger != nil {
            let actionTitle = dic.localizedString(forKey: s_keyConfirm) ?? "Check".localized
            buttons.append(.init(title: actionTitle, result: .confirm))
        } else {
            if let confirmCategory = dic["checkCategory"] as? String,
               let handler = await PushManager.shared.dicNotificationHandlers[confirmCategory] {
                 // checkCategory
                useConfirmTrigger = TriggerAsyncBlockAction<UNNotification>.init { (aNotif) async throws in
                    try await handler.clickActions.trigger(with: aNotif)
                }.eraseToAny()
            }
        }
        
        let alertResult = await Store<AlertState>.shared(on: sceneId ?? .main).showAlert(title, message, buttons)
        
        if alertResult == .confirm {
            try await useConfirmTrigger?.trigger(with: data)
        }
    }
}


extension Dictionary where Key == String {
    func localizedString(forKey: String) -> String? {
        let locKey = forKey + "LocKey"
        return (self[locKey] as? String)?.localized ?? (self[forKey] as? String)
    }
}

extension String {
    var localized: String {
        return Bundle.main.localizedString(forKey: self, value: nil, table: nil)
    }
}
