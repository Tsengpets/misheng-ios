//
//  FullBridge.swift
//  MishengFull
//
//  WKScriptMessageHandler 原生桥：把前端 Capacitor 插件调用路由到 Swift 原生能力。
//
//  共享约定（与并行子代理提供的 ModBackendRouter 对齐，不得改签名）：
//  `final class ModBackendRouter: @unchecked Sendable {
//      static let shared = ModBackendRouter()
//      func handle(method: String, path: String, query: [String: String],
//                  headers: [String: String], body: Data)
//          async -> (status: Int, headers: [String: String], body: Data)
//  }`
//  httpRequest 目标 host 为 127.0.0.1 / localhost 且端口 5098 时，移交 ModBackendRouter。
//

import Foundation
import WebKit
import UIKit

@MainActor
final class FullBridge: NSObject, ObservableObject, WKScriptMessageHandler {

    // MARK: - Dependencies

    /// 复用 Shared 小客户端后端（搜索 / 解析 / 歌词 / 封面），启动时拉起。
    private let backend = LocalBackend.shared
    /// 独立的本地音频代理：承载本地曲库流与 registerRemoteAudio 注册的远程 CDN 流。
    /// （Shared/LocalProxyServer 已固定只认 /stream/<token> 与 /cover/<token> 两条路由，
    /// 远程音频统一挂到 /stream/<token> 下，返回给前端的 URL 由本桥拼装。）
    private let audioProxy = LocalProxyServer()
    private var audioPort: UInt16 = 0
    private var remoteTargets: [String: LocalProxyServer.Target] = [:]

    private weak var webView: WKWebView?
    private var audioRemote: FullAudioRemote?

    /// 异步调用挂起的 continuation（按 JS 侧生成的 id 配对）。
    private var continuations: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private let lock = NSLock()

    // MARK: - Lifecycle

    func attach(webView: WKWebView) {
        self.webView = webView
        self.audioRemote = FullAudioRemote(webView: webView)
        audioProxy.streamTarget = { [weak self] token in self?.remoteTargets[token] }
        audioProxy.coverTarget = { [weak self] token in self?.remoteTargets[token] }
    }

    /// App 启动时调用：拉起本地后端与音频代理。
    func prepareBackend() async {
        do {
            _ = try await backend.start()
        } catch {
            NSLog("[FullBridge] LocalBackend.start() failed: \(error.localizedDescription)")
        }
        do {
            if audioPort == 0 {
                audioPort = try await audioProxy.start()
            }
        } catch {
            NSLog("[FullBridge] audioProxy.start() failed: \(error.localizedDescription)")
        }
    }

    /// 配置 AVAudioSession 为播放（.playback），允许后台音频。
    func activateAudioSession() {
        audioRemote?.activateSession()
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        let action = body["action"] as? String ?? ""
        let id = body["id"] as? String
        let payload = (body["payload"] as? [String: Any]) ?? [:]
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.handle(action: action, payload: payload)
                self.resolve(id: id, payload: result)
            } catch {
                self.reject(id: id, error: error.localizedDescription)
            }
        }
    }

    // MARK: - Dispatch

    private func handle(action: String, payload: [String: Any]) async throws -> [String: Any] {
        switch action {
        // ---- P0 网络 ----
        case "httpRequest":
            return try await handleHttpRequest(payload)

        // ---- P0 本地音频服务 / 远程音频代理 ----
        case "localAudioServerPort":
            return ["port": Int(audioPort)]
        case "registerRemoteAudio":
            return try registerRemoteAudio(payload)

        // ---- Cookie（P1 登录链路）----
        case "cookiesGetAll":
            return await cookiesGetAll(payload)
        case "cookiesGetBatch":
            return await cookiesGetBatch(payload)
        case "cookiesGet":
            return await cookiesGet(payload)
        case "cookiesSet":
            return await cookiesSet(payload)
        case "cookiesRemove":
            return await cookiesRemove(payload)
        case "cookiesRemoveBatch":
            return await cookiesRemoveBatch(payload)

        // ---- Mod 清单 ----
        case "foliaModsList":
            return foliaModsList()

        // ---- Mod 存储（退化实现：JS 侧 localStorage 兜底，这里返回空成功）----
        case "foliaNodeReadData":
            return ["json": "{}"]
        case "foliaNodeWriteData":
            return ["ok": true]

        // ---- 播放状态 / 后台媒体控制 ----
        case "updatePlaybackState":
            audioRemote?.update(payload)
            return ["ok": true]
        case "clearPlaybackState":
            audioRemote?.clear()
            return ["ok": true]

        // ---- 文件选择 / 导出 / 分享（MVP：占位成功）----
        case "pickFile":
            return ["tracks": []]
        case "pickAudioFiles":
            return ["tracks": []]
        case "pickAudioFolder":
            return ["tracks": []]
        case "saveTextFile":
            return ["saved": true]
        case "shareTextFile":
            return ["ok": true]

        // ---- FoliaMusicdlNative ----
        case "ensureServer":
            return ["message": "正在启动本地音乐服务"]
        case "shareFile":
            return ["ok": true]

        // ---- 其余 P2 能力：统一 generic ok，避免 Promise 悬挂 ----
        default:
            return ["ok": true]
        }
    }

    // MARK: - HTTP 代理

    private func handleHttpRequest(_ payload: [String: Any]) async throws -> [String: Any] {
        guard let rawUrl = payload["url"] as? String, !rawUrl.isEmpty,
              let url = URL(string: rawUrl) else {
            throw FullBridgeError.invalidRequest("httpRequest 缺少有效 url")
        }

        let method = (payload["method"] as? String ?? "GET").uppercased()
        let headers = stringMap(payload["headers"])
        let bodyText = payload["bodyText"] as? String ?? ""
        let bodyBase64 = payload["bodyBase64"] as? String ?? ""
        let body: Data? = !bodyBase64.isEmpty
            ? Data(base64Encoded: bodyBase64)
            : (!bodyText.isEmpty ? Data(bodyText.utf8) : nil)

        // 回环 5098 交给 ModBackendRouter（对方提供的后端路由实现）。
        let host = url.host ?? ""
        if ["127.0.0.1", "localhost", "::1"].contains(host), (url.port ?? 80) == 5098 {
            let query = Self.queryItems(of: url)
            let result = await ModBackendRouter.shared.handle(
                method: method,
                path: url.path,
                query: query,
                headers: headers,
                body: body ?? Data())
            return Self.httpResponse(status: result.status,
                                    headers: result.headers,
                                    body: result.body)
        }

        // 其余主机走 URLSession。
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        let timeoutMs = payload["timeoutMs"] as? Int ?? 15000
        request.timeoutInterval = max(1.0, TimeInterval(timeoutMs) / 1000.0)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        // sendCookies:false 时不带 WebView cookie 罐里的凭证（匿名取流场景）。
        if let sendCookies = payload["sendCookies"] as? Bool, !sendCookies {
            request.httpShouldHandleCookies = false
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            return Self.httpResponse(status: http?.statusCode ?? 0,
                                    headers: http?.allHeaderFields ?? [:],
                                    body: data)
        } catch {
            throw FullBridgeError.network(error.localizedDescription)
        }
    }

    /// 把 URLSession / ModBackendRouter 的响应统一成前端消费的形状：
    /// `{status, headers:[{name,value}], bodyBase64}`（与 FoliaNative.httpRequest 对齐）。
    private static func httpResponse(status: Int,
                                      headers: [AnyHashable: Any],
                                      body: Data) -> [String: Any] {
        var headerList: [[String: String]] = []
        for (key, value) in headers {
            guard let name = key as? String else { continue }
            headerList.append(["name": name, "value": String(describing: value)])
        }
        return [
            "status": status,
            "headers": headerList,
            "bodyBase64": body.base64EncodedString(),
        ]
    }

    private static func httpResponse(status: Int,
                                      headers: [String: String],
                                      body: Data) -> [String: Any] {
        let mapped: [AnyHashable: Any] = headers
        return httpResponse(status: status, headers: mapped, body: body)
    }

    private static func queryItems(of url: URL) -> [String: String] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return [:]
        }
        var result: [String: String] = [:]
        components.queryItems?.forEach { item in
            result[item.name] = item.value ?? ""
        }
        return result
    }

    private func stringMap(_ value: Any?) -> [String: String] {
        guard let dict = value as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (key, item) in dict {
            result[key] = String(describing: item)
        }
        return result
    }

    // MARK: - 远程音频注册

    private func registerRemoteAudio(_ payload: [String: Any]) throws -> [String: Any] {
        guard let raw = payload["url"] as? String, !raw.isEmpty,
              let url = URL(string: raw) else {
            throw FullBridgeError.invalidRequest("registerRemoteAudio 缺少有效 url")
        }
        let headers = stringMap(payload["headers"])
        let token = UUID().uuidString
        remoteTargets[token] = LocalProxyServer.Target(url: url, headers: headers)
        guard audioPort != 0 else {
            throw FullBridgeError.invalidRequest("本地音频代理尚未启动")
        }
        // LocalProxyServer 现有路由为 /stream/<token>；前端只消费返回的 URL，不关心路径段名。
        return ["url": "http://127.0.0.1:\(audioPort)/stream/\(token)"]
    }

    // MARK: - FoliaMods.list

    private func foliaModsList() -> [String: Any] {
        // NativeMod 形状（androidModsBridge.ts:86-95）：
        // {id, dir, manifest: JSON 字符串, digest, enabled, clientUrl, rootUrl, signature}
        let manifest = loadModManifest()
        let manifestString: String
        if let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.fragmentsAllowed]),
           let text = String(data: data, encoding: .utf8) {
            manifestString = text
        } else {
            manifestString = "{}"
        }
        let clientUrl = "app://localhost/mods/musicdl/client.mjs"
        let nativeMod: [String: Any] = [
            "id": "musicdl",
            "dir": "musicdl",
            "manifest": manifestString,
            "digest": "",
            "enabled": true,
            "clientUrl": clientUrl,
            "rootUrl": "app://localhost/mods/musicdl",
            "signature": ["status": "builtin"],
        ]
        return ["mods": [nativeMod]]
    }

    /// 从 Bundle 读取内置 musicdl mod.json；读取失败时回退到最小内联清单。
    private func loadModManifest() -> [String: Any] {
        let candidates = [
            "mods/musicdl/mod.json",
            "public/mods/musicdl/mod.json",
        ]
        for name in candidates {
            if let url = Bundle.main.url(forResource: name, withExtension: nil),
               let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return json
            }
        }
        return [
            "folium": 2,
            "id": "musicdl",
            "name": "musicdl · 在线音乐与缓存",
            "version": "2.4.0",
            "permissions": ["net.fetch", "playback.control", "playback.queue", "filesystem.data"],
            "client": "client.mjs",
            "sources": [],
        ]
    }

    // MARK: - Cookie 罐

    private func cookieStore() -> WKWebsiteDataStore {
        WKWebsiteDataStore.default()
    }

    private func filterCookies(_ cookies: [HTTPCookie],
                               url: String?,
                               domain: String?) -> [HTTPCookie] {
        let host = { () -> String? in
            guard let url, let parsed = URL(string: url) else { return nil }
            return parsed.host
        }()
        let domainFilter = domain ?? host
        return cookies.filter { cookie in
            guard let domainFilter, !domainFilter.isEmpty else { return true }
            return matchesDomain(cookie.domain, suffix: domainFilter)
        }
    }

    private func matchesDomain(_ cookieDomain: String, suffix: String) -> Bool {
        let cd = cookieDomain.lowercased().trimmingCharacters(in: .init(charactersIn: "."))
        let sd = suffix.lowercased().trimmingCharacters(in: .init(charactersIn: "."))
        return cd == sd || cd.hasSuffix(".\(sd)")
    }

    private func cookieRow(_ cookie: HTTPCookie) -> [String: Any] {
        [
            "name": cookie.name,
            "value": cookie.value,
            "domain": cookie.domain,
            "path": cookie.path,
            "secure": cookie.isSecure,
            "session": cookie.expiresDate == nil,
            "httpOnly": cookie.isHTTPOnly,
        ]
    }

    private func cookiesGetAll(_ payload: [String: Any]) async -> [String: Any] {
        let cookies = await cookieStore().httpCookieStore.allCookies()
        let rows = filterCookies(cookies, url: payload["url"] as? String, domain: payload["domain"] as? String)
            .map(cookieRow)
        return ["cookies": rows]
    }

    private func cookiesGetBatch(_ payload: [String: Any]) async -> [String: Any] {
        let targets = payload["targets"] as? [[String: Any]] ?? []
        let cookies = await cookieStore().httpCookieStore.allCookies()
        let results: [[[String: Any]]] = targets.map { target in
            let url = target["url"] as? String
            let domain = target["domain"] as? String
            return filterCookies(cookies, url: url, domain: domain).map(cookieRow)
        }
        return ["results": results]
    }

    private func cookiesGet(_ payload: [String: Any]) async -> [String: Any] {
        let cookies = await cookieStore().httpCookieStore.allCookies()
        let rows = filterCookies(cookies, url: payload["url"] as? String, domain: payload["domain"] as? String)
        let name = payload["name"] as? String
        let match = rows.first { $0.name == name }.map(cookieRow)
        return ["cookie": match ?? NSNull()]
    }

    private func cookiesSet(_ payload: [String: Any]) async -> [String: Any] {
        guard let name = payload["name"] as? String, !name.isEmpty else {
            return ["ok": false]
        }
        let value = payload["value"] as? String ?? ""
        let domain = payload["domain"] as? String
        let url = payload["url"] as? String
        var resolvedDomain: String? = nil
        if let domain, !domain.isEmpty {
            resolvedDomain = domain
        } else if let url, let host = URL(string: url)?.host {
            resolvedDomain = host
        }
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .path: payload["path"] as? String ?? "/",
        ]
        if let resolvedDomain { properties[.domain] = resolvedDomain }
        if payload["secure"] as? Bool == true { properties[.secure] = true }
        guard let cookie = HTTPCookie(properties: properties) else {
            return ["ok": false]
        }
        await cookieStore().httpCookieStore.setCookie(cookie)
        return ["ok": true]
    }

    private func cookiesRemove(_ payload: [String: Any]) async -> [String: Any] {
        let name = payload["name"] as? String
        let cookies = await cookieStore().httpCookieStore.allCookies()
        let store = cookieStore().httpCookieStore
        for cookie in filterCookies(cookies, url: payload["url"] as? String, domain: payload["domain"] as? String) {
            if let name, cookie.name != name { continue }
            // WKWebsiteDataStore 无删除 API：写入过期 cookie 使其失效。
            var expired: [HTTPCookiePropertyKey: Any] = cookie.properties ?? [:]
            expired[HTTPCookiePropertyKey.expires] = Date(timeIntervalSince1970: 0)
            if let expiredCookie = HTTPCookie(properties: expired) {
                await store.setCookie(expiredCookie)
            }
        }
        return ["ok": true]
    }

    private func cookiesRemoveBatch(_ payload: [String: Any]) async -> [String: Any] {
        let entries = payload["entries"] as? [[String: Any]] ?? []
        var removed = 0
        let store = cookieStore().httpCookieStore
        for entry in entries {
            let url = entry["url"] as? String
            let name = entry["name"] as? String
            let cookies = await store.allCookies()
            for cookie in filterCookies(cookies, url: url, domain: nil) {
                if let name, cookie.name != name { continue }
                var expired: [HTTPCookiePropertyKey: Any] = cookie.properties ?? [:]
                expired[HTTPCookiePropertyKey.expires] = Date(timeIntervalSince1970: 0)
                if let expiredCookie = HTTPCookie(properties: expired) {
                    await store.setCookie(expiredCookie)
                    removed += 1
                }
            }
        }
        return ["ok": true, "removed": removed]
    }

    // MARK: - 回灌前端

    private func resolve(id: String?, payload: [String: Any]) {
        guard let id else { return }
        lock.lock()
        let continuation = continuations.removeValue(forKey: id)
        lock.unlock()
        continuation?.resume(returning: payload)
        evaluate(Self.jsResolve(id: id, payload: payload))
    }

    private func reject(id: String?, error: String) {
        guard let id else { return }
        lock.lock()
        let continuation = continuations.removeValue(forKey: id)
        lock.unlock()
        continuation?.resume(throwing: FullBridgeError.network(error))
        evaluate(Self.jsReject(id: id, error: error))
    }

    /// 供 shim 注册的异步调用挂起：JS 侧 postMessage 携带 id，原生回灌时按 id 配对。
    func registerContinuation(id: String, continuation: CheckedContinuation<[String: Any], Error>) {
        lock.lock()
        continuations[id] = continuation
        lock.unlock()
    }

    private func evaluate(_ js: String) {
        guard let webView else { return }
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private static func jsResolve(id: String, payload: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])) ?? Data()
        let payloadText = String(data: data, encoding: .utf8) ?? "{}"
        return "window.__foliaNativeResolve && window.__foliaNativeResolve(\(jsQuote(id)), \(payloadText))"
    }

    private static func jsReject(id: String, error: String) -> String {
        let payload: [String: Any] = ["error": error]
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])) ?? Data()
        let payloadText = String(data: data, encoding: .utf8) ?? "{}"
        return "window.__foliaNativeResolve && window.__foliaNativeResolve(\(jsQuote(id)), \(payloadText))"
    }

    private static func jsQuote(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed])) ?? Data("\"\"".utf8)
        return String(data: data, encoding: .utf8) ?? "\"\""
    }
}

enum FullBridgeError: LocalizedError {
    case invalidRequest(String)
    case network(String)
    var errorDescription: String? {
        switch self {
        case .invalidRequest(let text), .network(let text): return text
        }
    }
}
