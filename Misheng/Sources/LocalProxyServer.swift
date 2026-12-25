import Foundation
import Network
final class LocalProxyServer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
struct Target {
let url: URL
let headers: [String: String]
}
enum ProxyError: LocalizedError {
case noPort
case badTarget
var errorDescription: String? {
switch self {
case .noPort: return "本地代理端口分配失败"
case .badTarget: return "本地代理没有找到音频地址"
}
}
}
private final class ProxyTask {
let connection: NWConnection
var headersSent = false
var isCover = false
var completed = false
init(connection: NWConnection, isCover: Bool) {
self.connection = connection
self.isCover = isCover
}
}
var streamTarget: ((String) -> Target?)?
var coverTarget: ((String) -> Target?)?
private let queue = DispatchQueue(label: "top.izuna.misheng.localproxy")
private let lock = NSLock()
private var listener: NWListener?
private var port: UInt16 = 0
private var started = false
private var startError: Error?
private var waiters: [CheckedContinuation<UInt16, Error>] = []
private var proxyTasks: [Int: ProxyTask] = [:]
private lazy var session: URLSession = {
let config = URLSessionConfiguration.ephemeral
config.timeoutIntervalForRequest = 30
config.timeoutIntervalForResource = 900
config.requestCachePolicy = .reloadIgnoringLocalCacheData
config.httpMaximumConnectionsPerHost = 6
let opQueue = OperationQueue()
opQueue.maxConcurrentOperationCount = 1
opQueue.name = "top.izuna.misheng.proxy.session"
return URLSession(configuration: config, delegate: self, delegateQueue: opQueue)
}()
func start() async throws -> UInt16 {
if port != 0 { return port }
if let startError { throw startError }
return try await withCheckedThrowingContinuation { continuation in
queue.async { [weak self] in
guard let self else {
continuation.resume(throwing: ProxyError.noPort)
return
}
if self.port != 0 {
continuation.resume(returning: self.port)
return
}
if let startError = self.startError {
continuation.resume(throwing: startError)
return
}
self.waiters.append(continuation)
guard !self.started else { return }
self.started = true
do {
let params = NWParameters.tcp
params.allowLocalEndpointReuse = true
let listener = try NWListener(using: params, on: .any)
self.listener = listener
listener.stateUpdateHandler = { [weak self, weak listener] state in
guard let self else { return }
switch state {
case .ready:
if let rawPort = listener?.port?.rawValue {
self.finishStart(.success(rawPort))
} else {
self.finishStart(.failure(ProxyError.noPort))
}
case .failed(let error):
self.finishStart(.failure(error))
default:
break
}
}
listener.newConnectionHandler = { [weak self] connection in
self?.accept(connection)
}
listener.start(queue: self.queue)
} catch {
self.finishStart(.failure(error))
}
}
}
}
private func finishStart(_ result: Result<UInt16, Error>) {
switch result {
case .success(let value):
port = value
startError = nil
case .failure(let error):
startError = error
}
let pending = waiters
waiters.removeAll()
for waiter in pending {
switch result {
case .success(let value): waiter.resume(returning: value)
case .failure(let error): waiter.resume(throwing: error)
}
}
}
private func accept(_ connection: NWConnection) {
connection.start(queue: queue)
receiveRequest(connection, buffer: Data())
}
private func receiveRequest(_ connection: NWConnection, buffer: Data) {
connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
guard let self else {
connection.cancel()
return
}
var accumulated = buffer
if let data { accumulated.append(data) }
if let separator = accumulated.range(of: Data("\r\n\r\n".utf8)) {
let head = accumulated.subdata(in: 0..<separator.lowerBound)
self.handle(requestHead: head, connection: connection)
} else if error != nil || isComplete || accumulated.count > 131072 {
connection.cancel()
} else {
self.receiveRequest(connection, buffer: accumulated)
}
}
}
private func handle(requestHead: Data, connection: NWConnection) {
guard let text = String(data: requestHead, encoding: .utf8) else {
sendSimple(connection, status: "400 Bad Request", body: "bad request")
return
}
let lines = text.components(separatedBy: "\r\n")
guard let first = lines.first else {
sendSimple(connection, status: "400 Bad Request", body: "bad request")
return
}
let parts = first.split(separator: " ")
guard parts.count >= 2 else {
sendSimple(connection, status: "400 Bad Request", body: "bad request")
return
}
let method = String(parts[0]).uppercased()
var path = String(parts[1])
if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
var requestHeaders: [String: String] = [:]
for line in lines.dropFirst() {
guard let colon = line.firstIndex(of: ":") else { continue }
let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
requestHeaders[key] = value
}
guard method == "GET" || method == "HEAD" else {
sendSimple(connection, status: "405 Method Not Allowed", body: "method not allowed")
return
}
let comps = path.split(separator: "/").map(String.init)
var target: Target?
var isCover = false
if comps.count >= 2 && comps[0] == "stream" {
target = streamTarget?(comps[1])
} else if comps.count >= 2 && comps[0] == "cover" {
isCover = true
target = coverTarget?(comps[1])
}
guard let target else {
sendSimple(connection, status: "404 Not Found", body: "not found")
return
}
var request = URLRequest(url: target.url)
request.httpMethod = "GET"
request.timeoutInterval = 30
request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
for (key, value) in target.headers {
request.setValue(value, forHTTPHeaderField: key)
}
if let range = requestHeaders["range"] {
request.setValue(range, forHTTPHeaderField: "Range")
}
let task = session.dataTask(with: request)
let proxyTask = ProxyTask(connection: connection, isCover: isCover)
lock.lock()
proxyTasks[task.taskIdentifier] = proxyTask
lock.unlock()
task.resume()
}
private func taskFor(_ task: URLSessionTask) -> ProxyTask? {
lock.lock()
defer { lock.unlock() }
return proxyTasks[task.taskIdentifier]
}
private func removeTask(_ task: URLSessionTask) -> ProxyTask? {
lock.lock()
defer { lock.unlock() }
return proxyTasks.removeValue(forKey: task.taskIdentifier)
}
private func headerData(for response: HTTPURLResponse, isCover: Bool) -> Data {
let status = response.statusCode
let reason = status == 206 ? "Partial Content" : (HTTPURLResponse.localizedString(forStatusCode: status).capitalized)
var lines = ["HTTP/1.1 \(status) \(reason)"]
let contentType = response.value(forHTTPHeaderField: "Content-Type")
?? (isCover ? "image/jpeg" : "audio/mpeg")
lines.append("Content-Type: \(contentType)")
if let length = response.value(forHTTPHeaderField: "Content-Length") {
lines.append("Content-Length: \(length)")
}
if let contentRange = response.value(forHTTPHeaderField: "Content-Range") {
lines.append("Content-Range: \(contentRange)")
}
lines.append("Accept-Ranges: bytes")
lines.append("Access-Control-Allow-Origin: *")
lines.append("Cache-Control: no-store")
lines.append("Connection: close")
lines.append("")
lines.append("")
return Data(lines.joined(separator: "\r\n").utf8)
}
private func sendSimple(_ connection: NWConnection, status: String, body: String) {
let payload = Data(body.utf8)
let header = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
connection.send(content: Data(header.utf8), completion: .contentProcessed({ _ in }))
connection.send(content: payload, isComplete: true, completion: .contentProcessed({ _ in
connection.cancel()
}))
}
func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
guard let proxyTask = taskFor(dataTask), let http = response as? HTTPURLResponse else {
completionHandler(.cancel)
return
}
guard http.statusCode == 200 || http.statusCode == 206 else {
_ = removeTask(dataTask)
sendSimple(proxyTask.connection, status: "502 Bad Gateway", body: "upstream error \(http.statusCode)")
completionHandler(.cancel)
return
}
if !proxyTask.headersSent {
proxyTask.headersSent = true
let head = headerData(for: http, isCover: proxyTask.isCover)
proxyTask.connection.send(content: head, completion: .contentProcessed({ _ in }))
}
completionHandler(.allow)
}
func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
guard let proxyTask = taskFor(dataTask), !data.isEmpty else { return }
proxyTask.connection.send(content: data, completion: .contentProcessed({ _ in }))
}
func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
guard let proxyTask = removeTask(task) else { return }
if let error, !proxyTask.headersSent {
sendSimple(proxyTask.connection, status: "502 Bad Gateway", body: error.localizedDescription)
return
}
if proxyTask.headersSent {
proxyTask.connection.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed({ _ in
proxyTask.connection.cancel()
}))
} else {
proxyTask.connection.cancel()
}
}
}
