//
//  ContentDeliverWrapper.swift
//  
//
//  Created by 黄磊 on 2020-04-24.
//

import Foundation
import TriggerableAction
import UserNotifications

/// 内容推送处理包装器
struct ContentDeliverConvert<T:Decodable>: DataConverter {
        
    func process(data: String) throws -> T {
        if let returnData = data as? T {
            return returnData
        }
        
        guard let aData = data.data(using: .utf8) else {
            throw Error.pushDetailNotExist
        }        
        
        let decoder = JSONDecoder()
        let newData = try decoder.decode(T.self, from: aData)
        return newData
    }
    
    enum Error : Swift.Error {
        case pushDetailNotExist
    }
}
