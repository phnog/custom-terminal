import Foundation
import Network
import Testing
@testable import MyTerminal

/// Testes de integração: sobe o servidor de verdade numa porta livre e
/// conversa com ele por TCP, mandando HTTP "à mão", como o curl faria.
@Suite(.timeLimit(.minutes(1)))
struct EventServerTests {

    private let token = "segredo-de-teste"

    /// Sobe um servidor numa porta escolhida pelo sistema (port: 0).
    private func startServer() async throws -> (EventServer, UInt16, Locked<[ReceivedEvent]>) {
        let received = Locked<[ReceivedEvent]>([])
        let server = EventServer(configuration: .init(port: 0, token: token)) { event in
            received.withLock { $0.append(event) }
        }
        let port = try await server.start()
        return (server, port, received)
    }

    private func post(_ path: String, body: String, token: String?, pid: String? = nil) -> String {
        var raw = "POST \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: \(Data(body.utf8).count)\r\n"
        if let token { raw += "X-MyTerminal-Token: \(token)\r\n" }
        if let pid { raw += "X-Claude-PID: \(pid)\r\n" }
        return raw + "\r\n" + body
    }

    private let sessionStart = #"{"hook_event_name":"SessionStart","session_id":"abc123"}"#

    @Test func recebeEventoValido() async throws {
        let (server, port, received) = try await startServer()
        defer { server.stop() }

        let response = try await RawHTTP.send(post("/event", body: sessionStart, token: token, pid: "4242"), port: port)

        #expect(response.hasPrefix("HTTP/1.1 204"))
        let events = received.withLock { $0 }
        #expect(events.count == 1)
        #expect(events.first?.event.kind == .sessionStart)
        #expect(events.first?.event.sessionId == "abc123")
        #expect(events.first?.pid == 4242)
    }

    @Test func recusaTokenErrado() async throws {
        let (server, port, received) = try await startServer()
        defer { server.stop() }

        let response = try await RawHTTP.send(post("/event", body: sessionStart, token: "errado"), port: port)

        #expect(response.hasPrefix("HTTP/1.1 401"))
        #expect(received.withLock { $0 }.isEmpty)   // nada foi entregue ao app
    }

    @Test func recusaSemToken() async throws {
        let (server, port, received) = try await startServer()
        defer { server.stop() }

        let response = try await RawHTTP.send(post("/event", body: sessionStart, token: nil), port: port)

        #expect(response.hasPrefix("HTTP/1.1 401"))
        #expect(received.withLock { $0 }.isEmpty)
    }

    @Test func recusaJSONInvalido() async throws {
        let (server, port, _) = try await startServer()
        defer { server.stop() }

        let response = try await RawHTTP.send(post("/event", body: "isso não é json", token: token), port: port)
        #expect(response.hasPrefix("HTTP/1.1 400"))
    }

    @Test func healthResponde() async throws {
        let (server, port, _) = try await startServer()
        defer { server.stop() }

        let response = try await RawHTTP.send("GET /health HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", port: port)
        #expect(response.hasPrefix("HTTP/1.1 200"))
        #expect(response.hasSuffix("ok"))
    }

    @Test func rotaDesconhecida() async throws {
        let (server, port, _) = try await startServer()
        defer { server.stop() }

        let response = try await RawHTTP.send("GET /nada HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", port: port)
        #expect(response.hasPrefix("HTTP/1.1 404"))
    }

    @Test func permissionAindaNaoDecide() async throws {
        // Fase 2 vai mudar isto. Por enquanto: entrega o evento e responde 204 (sem decisão).
        let (server, port, received) = try await startServer()
        defer { server.stop() }

        let body = #"{"hook_event_name":"PermissionRequest","session_id":"s","tool_name":"Bash","tool_input":{"command":"rm -rf x"}}"#
        let response = try await RawHTTP.send(post("/permission", body: body, token: token), port: port)

        #expect(response.hasPrefix("HTTP/1.1 204"))
        #expect(received.withLock { $0 }.first?.event.kind == .permissionRequest)
    }
}

// MARK: - Utilitários de teste

/// Um valor protegido por trava, para ser lido e escrito de threads diferentes.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }

    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock(); defer { lock.unlock() }
        return body(&value)
    }
}

/// Cliente TCP mínimo: manda um texto e devolve tudo o que o servidor responder.
enum RawHTTP {
    static func send(_ request: String, port: UInt16) async throws -> String {
        let connection = NWConnection(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let buffer = Locked(Data())
        let finished = Locked(false)

        return try await withCheckedThrowingContinuation { continuation in
            @Sendable func finish(_ result: Result<String, Error>) {
                let isFirst = finished.withLock { done in defer { done = true }; return !done }
                guard isFirst else { return }
                connection.cancel()
                continuation.resume(with: result)
            }

            @Sendable func readMore() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                    if let data { buffer.withLock { $0.append(data) } }
                    if let error {
                        finish(.failure(error))
                    } else if isComplete {
                        finish(.success(String(decoding: buffer.withLock { $0 }, as: UTF8.self)))
                    } else {
                        readMore()
                    }
                }
            }

            connection.stateUpdateHandler = { state in
                if case .failed(let error) = state { finish(.failure(error)) }
            }
            connection.start(queue: .global())
            connection.send(content: Data(request.utf8), completion: .contentProcessed { _ in })
            readMore()
        }
    }
}
