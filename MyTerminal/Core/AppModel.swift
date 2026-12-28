import Foundation
import Network
import Observation

/// O estado do app que a interface observa.
///
/// `@Observable`: quando uma propriedade muda, o SwiftUI redesenha
/// automaticamente as telas que a usam. Como o projeto usa o MainActor por
/// padrão, esta classe vive na thread da interface.
@Observable
final class AppModel {

    enum ServerStatus: Equatable {
        case stopped
        case starting
        case running(port: UInt16)
        case failed(String)
    }

    // MARK: Estado

    private(set) var serverStatus: ServerStatus = .stopped
    /// A árvore Projeto → Sessão → Agentes, montada a partir dos eventos.
    private(set) var graph = AgentGraph()
    /// Os eventos crus mais recentes primeiro (aba "Eventos", para depuração).
    private(set) var recentEvents: [ReceivedEvent] = []
    private(set) var totalEvents = 0
    private(set) var isPlayingDemo = false

    // MARK: Seleção (o que está aberto na tela)

    var selectedProjectId: String?
    var selectedSessionId: String?
    var selectedAgentKey: String?
    /// O arquivo aberto na sheet "ver arquivo" / "ver mudanças". `nil` = fechada.
    /// Fica aqui (e não num `@State` da tela) para o modo de captura poder abri-la.
    var presentedFile: FileSheetItem?

    var selectedProject: ProjectState? { selectedProjectId.flatMap { graph.projects[$0] } }
    var selectedSession: SessionState? { selectedSessionId.flatMap { graph.sessions[$0] } }
    var selectedAgent: AgentNode? { selectedAgentKey.flatMap { graph.agents[$0] } }

    private var server: EventServer?
    private let maxRecentEvents = 200

    // MARK: Servidor

    /// `true` quando o app está rodando "por baixo" dos testes automáticos.
    /// Nesse caso não abrimos a porta: ela pode estar em uso pelo app de verdade.
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    /// Lê/cria o token e liga o servidor.
    func start() async {
        guard server == nil else { return }
        serverStatus = .starting
        do {
            let token = try AuthToken.loadOrCreate()
            // O servidor chama isto em segundo plano; levamos para a thread da interface.
            let server = EventServer(configuration: .init(token: token)) { received in
                Task { @MainActor in self.receive(received) }
            }
            self.server = server
            let port = try await server.start()
            serverStatus = .running(port: port)
        } catch {
            server = nil
            serverStatus = .failed(Self.friendlyMessage(for: error))
        }
    }

    /// Traduz erros técnicos em algo que diga o que fazer.
    static func friendlyMessage(for error: Error) -> String {
        if case NWError.posix(.EADDRINUSE) = error {
            return "A porta \(EventServer.defaultPort) já está em uso. Provavelmente outra cópia do "
                + "My Terminal está aberta: encerre-a (botão direito no Dock → Encerrar) e abra de novo."
        }
        return error.localizedDescription
    }

    // MARK: Eventos

    func receive(_ received: ReceivedEvent) {
        totalEvents += 1
        recentEvents.insert(received, at: 0)
        if recentEvents.count > maxRecentEvents { recentEvents.removeLast() }

        graph.apply(received)

        // Se nada está selecionado, mostra o projeto que acabou de dar sinal de vida.
        if selectedProjectId == nil, let session = graph.sessions[received.event.sessionId] {
            selectProject(session.projectPath)
        }
        // Se a sessão aberta já terminou e começou outra no mesmo projeto, troca para a nova.
        if let session = graph.sessions[received.event.sessionId],
           session.projectPath == selectedProjectId,
           session.id != selectedSessionId,
           selectedSession?.ended ?? true {
            selectSession(session.id)
        }
    }

    // MARK: Seleção

    /// Abre um projeto: mostra a sessão mais recente e o agente principal dela.
    func selectProject(_ id: String?) {
        selectedProjectId = id
        let latest = id.flatMap { graph.sessions(ofProject: $0).first }
        selectSession(latest?.id)
    }

    func selectSession(_ id: String?) {
        selectedSessionId = id
        selectedAgentKey = id.map { AgentGraph.mainKey($0) }
    }

    /// Abre um agente específico (ex.: clicando em "Agentes ativos" na sidebar).
    func selectAgent(_ node: AgentNode) {
        if let session = graph.sessions[node.sessionId] {
            selectedProjectId = session.projectPath
            selectedSessionId = session.id
        }
        selectedAgentKey = node.id
    }

    // MARK: Demonstração

    /// Reproduz as sessões gravadas na Fase 0, devagar, como se fossem ao vivo.
    func playDemo() async {
        guard !isPlayingDemo else { return }
        isPlayingDemo = true
        defer { isPlayingDemo = false }
        for name in SampleSessions.names {
            guard let events = try? SampleSessions.load(name) else { continue }
            for e in events {
                receive(ReceivedEvent(receivedAt: Date(), pid: e.pid, event: e.event))
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    /// Apaga tudo o que foi recebido até agora.
    func clear() {
        graph = AgentGraph()
        recentEvents = []
        totalEvents = 0
        presentedFile = nil
        selectProject(nil)
    }
}
