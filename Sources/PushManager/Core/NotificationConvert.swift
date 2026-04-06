//
//  ClickActionWrapper.swift
//  
//
//  Created by 黄磊 on 2020-04-24.
//

import Foundation
import TriggerableAction
import UserNotifications

/// 点击通知处理事件包装器
struct NotificationConvert<T:Decodable>: DataConverter {
    func process(data: UNNotification) throws -> T {
        guard let aString = data.request.content.userInfo[s_keyPushDetail] as? String,
            let aData = aString.data(using: .utf8) else {
                throw Error.pushDetailNotExist
        }
        
        let decoder = JSONDecoder()
        return try decoder.decode(T.self, from: aData)
    }
    
    enum Error : Swift.Error {
        case pushDetailNotExist
    }
}


