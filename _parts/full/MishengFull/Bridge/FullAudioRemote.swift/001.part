//
//  FullAudioRemote.swift
//  MishengFull
//
//  AVAudioSession + MPNowPlayingInfoCenter + MPRemoteCommandCenter 桥接：
//  前端 updatePlaybackState 写锁屏/通知栏元数据；原生锁屏按键回灌前端
//  CustomEvent('folia-native-media-action', { detail: { action } })。
//
//  action 字符串与前端监听端对齐（useNativeMediaActions.ts:15-19）：
//  play / pause / toggle / next / previous / seek。
//

import Foundation
import MediaPlayer
import UIKit
import WebKit

@MainActor
final class FullAudioRemote {

    private weak var webView: WKWebView?
    private var commandsRegistered = false

    init(webView: WKWebView?) {
        self.webView = webView
    }

    // MARK: - AVAudioSession

    func activateSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            NSLog("[FullAudioRemote] AVAudioSession activate failed: \(error.localizedDescription)")
        }
        registerCommands()
    }

    // MARK: - 锁屏元数据

    func update(_ payload: [String: Any]) {
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = payload["title"] as? String ?? "Unknown Song"
        info[MPMediaItemPropertyArtist] = payload["artist"] as? String ?? ""
        info[MPMediaItemPropertyAlbumTitle] = payload["album"] as? String ?? ""

        let position = Self.seconds(payload["position"])
        let duration = Self.seconds(payload["duration"])
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        let playing = payload["playing"] as? Bool ?? false
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0

        if let coverUrl = payload["coverUrl"] as? String, !coverUrl.isEmpty,
           let url = URL(string: coverUrl) {
            Self.loadArtwork(url: url) { artwork in
                guard let artwork else {
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
                    return
                }
                info[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        } else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private static func seconds(_ value: Any?) -> Double {
        // 前端 position/duration 单位为毫秒（nativePlaybackBridge.ts:44-45）。
        guard let number = value as? NSNumber else { return 0 }
        return max(0, number.doubleValue / 1000.0)
    }

    private static func loadArtwork(url: URL, completion: @escaping (MPMediaItemArtwork?) -> Void) {
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let image = UIImage(data: data) else {
                completion(nil)
                return
            }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            completion(artwork)
        }.resume()
    }

    // MARK: - 远程命令 → 前端事件

    private func registerCommands() {
        guard !commandsRegistered else { return }
        commandsRegistered = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            self?.dispatch("play")
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.dispatch("pause")
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.dispatch("toggle")
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.dispatch("next")
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.dispatch("previous")
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.dispatch("seek", position: positionEvent.positionTime)
            return .success
        }
    }

    private func dispatch(_ action: String, position: Double? = nil) {
        guard let webView else { return }
        let js: String
        if let position {
            js = "window.__foliaDispatchMediaAction && window.__foliaDispatchMediaAction(\(Self.quote(action)), \(position))"
        } else {
            js = "window.__foliaDispatchMediaAction && window.__foliaDispatchMediaAction(\(Self.quote(action)))"
        }
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private static func quote(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed])) ?? Data("\"\"".utf8)
        return String(data: data, encoding: .utf8) ?? "\"\""
    }
}
