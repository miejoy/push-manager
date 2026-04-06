//
//  ExecuteBlockAction.swift
//  push-manager
//
//  Created by 黄磊 on 2026/3/22.
//


import TriggerableAction
import UserNotifications

public struct ExecuteBlockAction: TriggerableAsyncAction {
    
    let run: @Sendable (_ data: UNNotification) async throws -> Void
    
    public init(_ run: @Sendable @escaping (_: UNNotification) async throws -> Void) {
        self.run = run
    }
    
    public func trigger(with data: UNNotification) async throws {
        try await run(data)
    }
}
