import Foundation

enum APIError: LocalizedError {
    case badURL
    case badResponse(Int)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址无效"
        case .badResponse(let code): return "服务器返回错误（HTTP \(code)）"
        case .server(let message): return message
        }
    }
}

enum SearchEvent {
    case result(Track)
    case sourceStart(String)
    case sourceDone(String)
    case sourceError(String, String)
    case done(Int)
}

final class APIClient {
    private let session: URLSession
    private let decoder = JSONDecoder()

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 180
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["Accept-Language": "zh-CN"]
        session = URLSession(configuration: config)
    }

    private func request(_ base: URL, _ path: String, query: [URLQueryItem] = []) throws -> URLRequest {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty { comps?.queryItems = query }
        guard let url = comps?.url else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func data(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse(0) }
        guard (200..<300).contains(http.statusCode) else {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let msg = obj["error"] as? String {
                throw APIError.server(msg)
            }
            throw APIError.badResponse(http.statusCode)
        }
        return data
    }

    func status(base: URL) async throws -> StatusResult {
        let req = try request(base, "api/status")
        let d = try await data(req)
        return try decoder.decode(StatusResult.self, from: d)
    }

    func sources(base: URL) async throws -> [SourceInfo] {
        let req = try request(base, "api/sources")
        let d = try await data(req)
        return try decoder.decode([SourceInfo].self, from: d)
    }

    func lyric(base: URL, token: String) async throws -> String {
        let req = try request(base, "api/lyric/\(token)")
        let d = try await data(req)
        return (try? decoder.decode(LyricResult.self, from: d))?.lyric ?? ""
    }

    func resolveQuality(base: URL, token: String, quality: String) async throws -> QualityResult {
        var req = try request(base, "api/quality")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["token": token, "quality": quality])
        let d = try await data(req)
        return try decoder.decode(QualityResult.self, from: d)
    }

    func search(base: URL, keyword: String, sources: [String]) -> AsyncThrowingStream<SearchEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    var req = try self.request(base, "api/search", query: [
                        URLQueryItem(name: "q", value: keyword),
                        URLQueryItem(name: "sources", value: sources.joined(separator: ","))
                    ])
                    req.timeoutInterval = 180
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                    let (bytes, response) = try await self.session.bytes(for: req)
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        throw APIError.badResponse((response as? HTTPURLResponse)?.statusCode ?? 0)
                    }
                    var event = ""
                    var dataLines: [String] = []
                    func flush() {
                        guard !dataLines.isEmpty else {
                            event = ""
                            return
                        }
                        let payload = dataLines.joined(separator: "\n")
                        let name = event.isEmpty ? "message" : event
                        event = ""
                        dataLines = []
                        if let parsed = self.parseEvent(name: name, payload: payload) {
                            continuation.yield(parsed)
                        }
                    }
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if line.isEmpty {
                            flush()
                            continue
                        }
                        if line.hasPrefix(":") { continue }
                        if line.hasPrefix("event:") {
                            event = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            var value = String(line.dropFirst(5))
                            if value.hasPrefix(" ") { value.removeFirst() }
                            dataLines.append(value)
                        }
                    }
                    flush()
                    continuation.finish()
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func parseEvent(name: String, payload: String) -> SearchEvent? {
        guard let data = payload.data(using: .utf8) else { return nil }
        switch name {
        case "result":
            guard let track = try? decoder.decode(Track.self, from: data), !track.token.isEmpty else { return nil }
            return .result(track)
        case "source_start":
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return .sourceStart((obj?["source"] as? String) ?? "")
        case "source_done":
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return .sourceDone((obj?["source"] as? String) ?? "")
        case "source_error":
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return .sourceError((obj?["source"] as? String) ?? "", (obj?["message"] as? String) ?? "音源异常")
        case "done":
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return .done((obj?["count"] as? Int) ?? 0)
        default:
            return nil
        }
    }
}
