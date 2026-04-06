//
//  ContentDeliverHandler.swift
//  push-manager
//
//  Created by 黄磊 on 2026/3/23.
//

import TriggerableAction

/// 内容推送处理器，用于处理 content-available 后台推送
public struct ContentDeliverHandler<T: Decodable>: TriggerableAsyncResultAction {
    let run: @Sendable (_ data: T) async throws -> Bool
    
    public init(_ run: @Sendable @escaping (_: T) async throws -> Bool) {
        self.run = run
    }
    
    public func trigger(with data: T) async throws -> Bool {
        try await run(data)
    }
}
