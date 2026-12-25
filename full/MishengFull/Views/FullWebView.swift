//
//  FullWebView.swift
//  MishengFull
//
//  UIViewRepresentable 容器：WKWebView + 自定义 scheme `app://localhost/` 静态资源处理器，
//  注入 document-start shim，注册 'folia' 脚本消息通道，并处理进程终止重建。
//

import SwiftUI
import WebKit

struct FullWebView: UIViewRepresentable {

    @ObservedObject var bridge: FullBridge

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let preferences = WKPreferences()
        preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.preferences = preferences

        // 自定义 scheme 承载本地静态资源（public/ 与 mods/）。
        let schemeHandler = FullSchemeHandler()
        configuration.setURLSchemeHandler(schemeHandler, forURLScheme: "app")

        let userContentController = WKUserContentController()
        userContentController.add(bridge, name: "folia")
        if let shimSource = Self.loadShimSource() {
            let shimScript = WKUserScript(source: shimSource,
                                          injectionTime: .atDocumentStart,
                                          forMainFrameOnly: true)
            userContentController.addUserScript(shimScript)
        }
        configuration.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true

        bridge.attach(webView: webView)
        context.coordinator.bridge = bridge
        context.coordinator.schemeHandler = schemeHandler
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        webView.load(URLRequest(url: URL(string: "app://localhost/index.html")!))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // 容器布局由 SwiftUI 管理，无需手动更新。
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private static func loadShimSource() -> String? {
        guard let url = Bundle.main.url(forResource: "Bridge/folia-shim.js", withExtension: nil),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        weak var bridge: FullBridge?
        weak var schemeHandler: FullSchemeHandler?

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // WebView 内容进程被系统终止后重建页面，避免白屏。
            webView.reload()
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            // window.open 场景：留在当前 WebView 导航，避免弹出空壳。
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}

// MARK: - 自定义 scheme 静态资源处理器

final class FullSchemeHandler: NSObject, WKURLSchemeHandler {

    private static let bundleRoot = Bundle.main.resourceURL

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            Self.fail(urlSchemeTask, FullSchemeError.missingURL)
            return
        }
        do {
            let path = url.path
            let relative = path == "/" ? "/index.html" : path

            // 资源候选：public/ 根目录优先，其次 bundle 根（mods/ 直接打包在 Resources/mods）。
            let candidates = ["public" + relative, relative]
            var data: Data?
            var mime: String = "application/octet-stream"

            for candidate in candidates {
                if let resource = Self.bundleRoot?.appendingPathComponent(candidate),
                   FileManager.default.fileExists(atPath: resource.path),
                   let loaded = try? Data(contentsOf: resource) {
                    data = loaded
                    mime = Self.mimeType(for: candidate)
                    break
                }
            }

            // SPA 兜底：未知路由回退到 index.html（带扩展名的资源缺失仍回 404，避免 JS 被 HTML 顶替）。
            let ext = (relative as NSString).pathExtension.lowercased()
            let isRouteLike = ext.isEmpty || ext == "html"
            if data == nil, isRouteLike,
               let index = Self.bundleRoot?.appendingPathComponent("public/index.html"),
               FileManager.default.fileExists(atPath: index.path),
               let loaded = try? Data(contentsOf: index) {
                data = loaded
                mime = Self.mimeType(for: "public/index.html")
            }

            guard let body = data else {
                Self.respond(status: 404, url: url, mime: "text/plain; charset=utf-8",
                             body: Data("Not Found".utf8), to: urlSchemeTask)
                return
            }

            // Range 可选：首期不做分片裁剪，整体回包；后端代理（LocalProxyServer）已承担音频 Range。
            Self.respond(status: 200, url: url, mime: mime, body: body, to: urlSchemeTask)
        } catch {
            Self.fail(urlSchemeTask, FullSchemeError.missingURL)
        }
    }

    private static func fail(_ task: WKURLSchemeTask, _ error: Error) {
        // 请求可能已被取消（stop 回调先于完成），didFail 抛异常时静默吞掉，避免 crash。
        try? task.didFailWithError(error)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // 请求取消：无需清理，didFinish/didFail 由 WebView 自行收口。
    }

    /// 拆分原始 MIME 字符串：WKWebView 自定义 scheme 的 URLResponse.mimeType 必须是纯 MIME
    /// （如 "text/html"），带 "; charset=..." 参数会被当成无效类型并退化为纯文本渲染。
    /// charset 通过 textEncodingName 单独传递。
    static func splitMime(_ raw: String) -> (mime: String, encoding: String?) {
        let parts = raw.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let base = parts.first ?? "application/octet-stream"
        var encoding: String? = nil
        for part in parts.dropFirst() where part.lowercased().hasPrefix("charset=") {
            let value = String(part.dropFirst("charset=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            if !value.isEmpty { encoding = value }
        }
        if encoding == nil {
            let textLike: Set<String> = [
                "text/html", "text/javascript", "text/css", "text/plain",
                "application/json", "application/manifest+json", "image/svg+xml"
            ]
            if textLike.contains(base.lowercased()) { encoding = "utf-8" }
        }
        return (base, encoding)
    }

    private static func respond(status: Int, url: URL, mime: String, body: Data,
                                to task: WKURLSchemeTask) {
        let parsed = splitMime(mime)
        let response = URLResponse(url: url, mimeType: parsed.mime,
                                   expectedContentLength: body.count,
                                   textEncodingName: parsed.encoding)
        // 任务被取消后再回调可能抛异常，统一 try? 兜底，避免 native 崩溃。
        try? task.didReceive(response)
        try? task.didReceive(body)
        try? task.didFinish()
    }

    private static func mimeType(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "html", "htm": return "text/html"
        case "js", "mjs", "cjs": return "text/javascript"
        case "css": return "text/css"
        case "json": return "application/json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "mp3": return "audio/mpeg"
        case "mp4", "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "ogg": return "audio/ogg"
        case "ico": return "image/x-icon"
        case "webmanifest": return "application/manifest+json"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}

enum FullSchemeError: Error {
    case missingURL
}
