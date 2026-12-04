import Foundation
import Network

/// Минимальный HTTP-сервер на 127.0.0.1.
/// POST /event — события хуков, отвечаем сразу.
/// POST /permission — запрос разрешения: соединение висит, пока ты не нажмёшь кнопку (или не выйдет время).
final class EventServer {
    typealias Handler = (_ path: String, _ body: [String: Any], _ reply: @escaping (Data) -> Void) -> Void

    private let listener: NWListener
    private let queue = DispatchQueue(label: "claudefriend.server")
    private let onRequest: Handler

    init(port: UInt16, onRequest: @escaping Handler) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Слушаем только localhost — снаружи к маскоту не достучаться
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        listener = try NWListener(using: params)
        self.onRequest = onRequest
    }

    func start() {
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                NSLog("ClaudeFriend: listener failed: \(error)")
            }
        }
        listener.start(queue: queue)
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }

            if let request = EventServer.parse(buf) {
                let obj = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
                let reply: (Data) -> Void = { body in EventServer.respond(conn, body: body) }
                DispatchQueue.main.async { self.onRequest(request.path, obj, reply) }
                return
            }
            if isComplete || error != nil || buf.count > 32_000_000 {
                conn.cancel()
                return
            }
            self.receive(conn, buffer: buf)
        }
    }

    /// Путь и тело запроса, если он пришёл целиком (по Content-Length)
    static func parse(_ buf: Data) -> (path: String, body: Data)? {
        guard let sep = buf.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let header = String(decoding: buf[buf.startIndex..<sep.lowerBound], as: UTF8.self)
        let lines = header.components(separatedBy: "\r\n")
        let requestLine = lines.first?.components(separatedBy: " ") ?? []
        let path = requestLine.count > 1 ? requestLine[1] : "/"

        var length = 0
        for line in lines where line.lowercased().hasPrefix("content-length:") {
            length = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
        }
        let body = buf[sep.upperBound...]
        return body.count >= length ? (path, Data(body.prefix(length))) : nil
    }

    private static func respond(_ conn: NWConnection, body: Data) {
        var resp = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        resp.append(body)
        conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
    }
}
