//
//  MishengFullApp.swift
//  MishengFull
//
//  SwiftUI @main 入口：创建并持有 FullBridge / FullWebView，启动本地后端并配置音频会话。
//

import SwiftUI
import AVFoundation

@main
struct MishengFullApp: App {

    @StateObject private var bridge = FullBridge()

    var body: some Scene {
        WindowGroup {
            FullWebView(bridge: bridge)
                .preferredColorScheme(.dark)
                .onAppear {
                    Task {
                        await bridge.prepareBackend()
                        bridge.activateAudioSession()
                    }
                }
        }
    }
}
