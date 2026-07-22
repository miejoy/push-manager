//
//  ClickOpenUrl.swift
//  
//
//  Created by 黄磊 on 2020-04-24.
//

import Foundation
import TriggerableAction
import SafariServices
// import MJModule
import DataFlow
import PresentFlow
import ViewFlow

import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// 点击通知以打开网页
public struct OpenUrlAction : TriggerableAsyncAction {
    
    public struct OpenUrl : Decodable, Sendable {
        let url : String
        let openInApp : Bool?
    }
    
    public let sceneId: SceneId?
    
    public init(_ sceneId: SceneId? = nil) {
        self.sceneId = sceneId
    }
    
    public func trigger(with data: OpenUrl) async {
        if let theUrl = URL(string: data.url) {
#if canImport(UIKit)
            if let result = data.openInApp, result {
                await Store<PresentState>.shared(on: sceneId ?? .main).present(SafariView.self, theUrl)
            } else {
                Task { @MainActor in
                    UIApplication.shared.open(theUrl, options: [:])
                }
            }
#else
            NSWorkspace.shared.open(theUrl)
#endif
        }
    }
}


#if canImport(UIKit)
public struct SafariView: PresentableView {
    public init(_ url: URL) {
        self.url = url
    }
    
    var url: URL
    var entersReaderIfAvailable: Bool = false
    
    public var content: some View {
        SafariViewRepresentable(url: url, enterReader: entersReaderIfAvailable)
            .toolbar(.hidden, for: .navigationBar)
            .ignoresSafeArea()
    }
}

@available(macOS, unavailable)
@available(watchOS, unavailable)
fileprivate struct SafariViewRepresentable: UIViewControllerRepresentable {
    let url: URL
    let enterReader: Bool
    
    func makeUIViewController(context: Context) -> SFSafariViewController {
    
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = enterReader
        
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.delegate = context.coordinator
        
        return vc
    }
    
    func updateUIViewController(_ controller: SFSafariViewController, context: UIViewControllerRepresentableContext<SafariViewRepresentable>) { }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
}

@available(macOS, unavailable)
@available(watchOS, unavailable)
extension SafariViewRepresentable {
    fileprivate final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let parent: SafariViewRepresentable
        
        init(_ parent: SafariViewRepresentable) {
            self.parent = parent
        }
    }
}
#endif
