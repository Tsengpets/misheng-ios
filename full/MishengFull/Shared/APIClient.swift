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

    func parsePlaylist(base: URL, url: String) async throws -> PlaylistParseResult {
        var req = try request(base, "api/playlist", query: [
            URLQueryItem(name: "url", value: url)
        ])
        req.timeoutInterval = 60
        let d = try await data(req)
        return try decoder.decode(PlaylistParseResult.self, from: d)
    }

    func search(base: URL, keyword: String, sources: [String]) -> AsyncThrowingStream<SearchEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    let jobId = try await self.startSearchJob(base: base, keyword: keyword, sources: sources)
                    var since = 0
                    var failures = 0
                    while !Task.isCancelled {
                        do {
                            let batch = try await self.pollSearchJob(base: base, jobId: jobId, since: since)
                            failures = 0
                            since = batch.nextSeq
                            for event in batch.events {
                                continuation.yield(event)
                            }
                            if batch.done { break }
                        } catch {
                            if Task.isCancelled { break }
                            failures += 1
                            if failures >= 5 { throw error }
                        }
                        try await Task.sleep(nanoseconds: 350_000_000)
                    }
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

    private func startSearchJob(base: URL, keyword: String, sources: [String]) async throws -> String {
        var req = try request(base, "api/search_job")
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "q": keyword,
            "sources": sources
        ])
        let d = try await data(req)
        guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let jobId = obj["job_id"] as? String, !jobId.isEmpty else {
            throw APIError.server("搜索任务创建失败")
        }
        return jobId
    }

    private func pollSearchJob(base: URL, jobId: String, since: Int) async throws -> (events: [SearchEvent], nextSeq: Int, done: Bool) {
        let req = try request(base, "api/search_job/\(jobId)", query: [
            URLQueryItem(name: "since", value: String(since))
        ])
        let d = try await data(req)
        guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw APIError.server("搜索返回格式异常")
        }
        if let err = obj["error"] as? String, !err.isEmpty {
            throw APIError.server(err)
        }
        var events: [SearchEvent] = []
        if let rawEvents = obj["events"] as? [[String: Any]] {
            for raw in rawEvents {
                let name = (raw["event"] as? String) ?? ""
                if let payload = raw["data"], JSONSerialization.isValidJSONObject(payload),
                   let data = try? JSONSerialization.data(withJSONObject: payload),
                   let parsed = parseEvent(name: name, payloadData: data) {
                    events.append(parsed)
                }
            }
        }
        let nextSeq = (obj["next_seq"] as? Int) ?? since
        let done = (obj["done"] as? Bool) ?? false
        return (events, nextSeq, done)
    }

    private func parseEvent(name: String, payload: String) -> SearchEvent? {
        guard let data = payload.data(using: .utf8) else { return nil }
        return parseEvent(name: name, payloadData: data)
    }

    private func parseEvent(name: String, payloadData data: Data) -> SearchEvent? {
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
