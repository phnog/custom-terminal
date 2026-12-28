import Foundation
import Network

/// Servidor HTTP local que recebe os eventos dos hooks.
///
/// Fluxo de um pedido:
///
///     hook.sh ──TCP──► NWListener ──► NWConnection ──► lê bytes ──► HTTPRequest.parse
///                                                                        │
///          ◄────────────── resposta (204, 401, …) ◄── handle(request) ◄──┘
///
/// Tudo acontece numa fila própria, em segundo plano. Os eventos válidos são
/// entregues pelo `onEvent`, e quem recebe leva para a thread da interface.
///
/// `@unchecked Sendable`: a classe tem estado (`listener`), mas todo acesso a ele
/// acontece de forma ordenada, então pode ser usada a partir de outras threads.
nonisolated final class EventServer: @unchecked Sendable {

    static let defaultPort: UInt16 = 47820

    struct Configuration: Sendable {
        /// 0 = o sistema escolhe uma porta livre (usado nos testes).
        var port: UInt16 = EventServer.defaultPort
        var token: String
        var maxBodySize = 8 * 1024 * 1024            // 8 MB
        var connectionTimeout: TimeInterval = 5      // segundos
    }

    private let config: Configuration
    private let onEvent: @Sendable (ReceivedEvent) -> Void
    private let queue = DispatchQueue(label: "dev.local.MyTerminal.EventServer")
    private var listener: NWListener?

    init(configuration: Configuration, onEvent: @escaping @Sendable (ReceivedEvent) -> Void) {
        self.config = configuration
        self.onEvent = onEvent
    }

    // MARK: - Ligar e desligar

    /// Começa a escutar. Devolve a porta em uso (útil quando `port` é 0).
    func start() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        // Só aceita conexões vindas do próprio Mac (127.0.0.1).
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback),
            port: NWEndpoint.Port(rawValue: config.port) ?? .any
        )

        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }

        // Espera o listener ficar pronto (ou falhar, ex.: porta já em uso).
        let once = ResumeOnce()
        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [config] state in
                switch state {
                case .ready:
                    once.run { continuation.resume(returning: listener.port?.rawValue ?? config.port) }
                case .failed(let error), .waiting(let error):
                    listener.cancel()
                    once.run { continuation.resume(throwing: error) }
                case .cancelled:
                    once.run { continuation.resume(throwing: CancellationError()) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - Conexões

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        // Se o cliente não terminar em N segundos, fecha (não fica pendurado).
        queue.asyncAfter(deadline: .now() + config.connectionTimeout) { [weak connection] in
            connection?.cancel()
        }
        receive(on: connection, buffer: Data())
    }

    /// Lê um pedaço; se o pedido ainda não chegou inteiro, chama a si mesma de novo.
    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] chunk, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let chunk { buffer.append(chunk) }

            switch HTTPRequest.parse(buffer, maxBodySize: self.config.maxBodySize) {
            case .complete(let request):
                self.send(self.handle(request), on: connection)
            case .tooLarge:
                self.send(HTTPResponse(status: 413, body: "corpo grande demais"), on: connection)
            case .invalid(let reason):
                self.send(HTTPResponse(status: 400, body: reason), on: connection)
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()                     // cliente desistiu no meio
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Rotas

    /// Decide a resposta para um pedido. Separado da rede para ficar fácil de testar.
    func handle(_ request: HTTPRequest) -> HTTPResponse {
        switch (request.method, request.path) {

        case ("GET", "/health"):
            // Sem token: só diz "o app está aberto". O hook usa isso para decidir rápido.
            return HTTPResponse(status: 200, body: "ok")

        case ("POST", "/event"), ("POST", "/permission"):
            guard AuthToken.matches(request.header(AuthToken.headerName), config.token) else {
                return HTTPResponse(status: 401, body: "token inválido")
            }
            guard let event = try? HookEvent.decode(request.body) else {
                return HTTPResponse(status: 400, body: "JSON inválido")
            }
            let pid = request.header("X-Claude-PID").flatMap { Int32($0) }
            onEvent(ReceivedEvent(receivedAt: Date(), pid: pid, event: event))

            // /permission: na Fase 2 esta conexão vai ESPERAR a sua decisão.
            // Por enquanto, 204 = "sem decisão", então o Claude Code pergunta
            // no terminal, como sempre.
            return HTTPResponse(status: 204)

        case (_, "/health"), (_, "/event"), (_, "/permission"):
            return HTTPResponse(status: 405, body: "método não permitido")

        default:
            return HTTPResponse(status: 404, body: "não encontrado")
        }
    }
}

/// Garante que um bloco rode uma única vez, mesmo chamado de várias threads.
/// (Uma "continuation" só pode ser retomada uma vez; retomar duas vezes trava o app.)
nonisolated private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ body: () -> Void) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { body() }
    }
}
