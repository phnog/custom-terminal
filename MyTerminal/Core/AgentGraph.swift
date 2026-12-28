import Foundation

// MARK: - Tipos

/// Situação de um agente. A ordem importa: ao resumir um projeto ou sessão,
/// vale a situação "mais urgente" (esperando você > rodando > ocioso > encerrado).
nonisolated enum AgentStatus: Int, Comparable, Sendable {
    case ended, idle, running, waiting
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Uma coisa que um agente fez: um pedido seu, uma ferramenta, uma permissão…
nonisolated struct Activity: Identifiable, Sendable {
    enum Kind: Sendable { case prompt, tool, permission, message, notification, sessionStart, sessionEnd }
    enum State: Sendable { case running, ok, failed, waiting, info }

    let id = UUID()
    let kind: Kind
    let time: Date
    var state: State
    var toolName: String? = nil
    var toolUseId: String? = nil
    /// Texto principal: resumo da ferramenta, seu pedido, a resposta do agente…
    var text: String? = nil
    var durationMs: Double? = nil
    var error: String? = nil
    /// Para chamadas da ferramenta `Agent`: qual subagente ela criou.
    var spawnedAgentKey: String? = nil
    /// Para `Write`/`Edit`/`MultiEdit`: o arquivo e o que foi escrito ou trocado.
    var fileChange: FileChange? = nil
}

/// Um nó da árvore: o agente principal de uma sessão ou um subagente.
nonisolated struct AgentNode: Identifiable, Sendable {
    /// Chave única: "<sessão>/main" ou "<sessão>/<agent_id>".
    let id: String
    /// `nil` = agente principal.
    let agentId: String?
    let sessionId: String
    var parentKey: String?
    /// "Principal" ou o tipo do subagente ("Explore", "Plan"…).
    var type: String
    /// O que pediram para ele fazer (vem do `description` da chamada `Agent`).
    var description: String?
    var status: AgentStatus
    var startedAt: Date
    var endedAt: Date?
    var childKeys: [String] = []
    var activities: [Activity] = []
    var transcriptPath: String?
    var lastMessage: String?
    /// Número do subagente entre os do mesmo tipo na sessão (1, 2, 3…).
    /// Serve para diferenciar "general-purpose #1" de "general-purpose #2".
    var ordinal = 1

    var isMain: Bool { agentId == nil }

    /// O nome mostrado em todas as telas.
    /// Principal → "Principal"; subagente → o que ele foi fazer (a descrição)
    /// ou, sem descrição, "tipo #número".
    var displayName: String {
        if isMain { return "Principal" }
        if let description, !description.isEmpty { return description }
        return "\(type) #\(ordinal)"
    }

    /// O que ele está fazendo agora (ferramenta em execução ou permissão pendente).
    var currentActivity: Activity? {
        activities.last { $0.state == .running || $0.state == .waiting }
    }
}

nonisolated struct SessionState: Identifiable, Sendable {
    let id: String
    var projectPath: String
    var pid: Int32?
    var startedAt: Date
    var lastActivityAt: Date
    /// O primeiro pedido seu nesta sessão: serve de "título".
    var title: String?
    var ended = false
    var transcriptPath: String?
    var mainKey: String { AgentGraph.mainKey(id) }
}

nonisolated struct ProjectState: Identifiable, Sendable {
    /// O caminho da pasta (`cwd`).
    let id: String
    var name: String
    var sessionIds: [String] = []
    var lastActivityAt: Date
}

/// Uma linha da árvore já "achatada" para desenhar, com os traços ├─ └─.
nonisolated struct TreeRow: Identifiable, Sendable {
    var id: String { node.id }
    let node: AgentNode
    let depth: Int
    let prefix: String
}

/// Um arquivo que o agente criou ou alterou, com a última mudança feita nele.
nonisolated struct ChangedFile: Identifiable, Sendable {
    var id: String { path }
    let path: String
    /// A atividade mais recente que mexeu neste arquivo (tem `fileChange`).
    let lastActivity: Activity
    /// Quantas vezes o agente mexeu nele.
    let changeCount: Int

    var change: FileChange? { lastActivity.fileChange }
}

/// Uma linha da timeline: a atividade + quem fez.
nonisolated struct TimelineEntry: Identifiable, Sendable {
    var id: UUID { activity.id }
    let agent: AgentNode
    let activity: Activity
}

// MARK: - O grafo

/// Monta a estrutura Projeto → Sessão → Agentes → Atividades a partir dos eventos.
///
/// É um `struct` com uma função `apply`: entra um evento, o estado muda.
/// Não sabe nada de rede nem de tela, por isso é fácil de testar.
nonisolated struct AgentGraph: Sendable {

    private(set) var projects: [String: ProjectState] = [:]
    private(set) var sessions: [String: SessionState] = [:]
    private(set) var agents: [String: AgentNode] = [:]

    /// Chamadas `Agent` que ainda não viraram subagente (esperando o `SubagentStart`).
    private var pendingSpawns: [String: [PendingSpawn]] = [:]
    private struct PendingSpawn: Sendable {
        let toolUseId: String?
        let parentKey: String
        let description: String?
        let subagentType: String?
    }

    static let maxActivitiesPerAgent = 500

    static func mainKey(_ sessionId: String) -> String { "\(sessionId)/main" }
    static func agentKey(_ sessionId: String, _ agentId: String) -> String { "\(sessionId)/\(agentId)" }

    // MARK: Aplicar um evento

    mutating func apply(_ received: ReceivedEvent) {
        let e = received.event
        let now = received.receivedAt
        let sid = e.sessionId

        ensureSession(for: received)
        // Quem fez a ação: o subagente (se tiver agent_id) ou o principal.
        let actor = e.agentId.map { ensureSubagent(agentId: $0, event: e, at: now) } ?? Self.mainKey(sid)

        switch e.kind {
        case .sessionStart:
            agents[actor]?.status = .idle
            addActivity(to: actor, Activity(kind: .sessionStart, time: now, state: .info, text: e.source))

        case .sessionEnd:
            sessions[sid]?.ended = true
            for key in nodeKeys(inSession: sid) where agents[key]?.status != .ended {
                agents[key]?.status = .ended
                agents[key]?.endedAt = now
            }
            addActivity(to: actor, Activity(kind: .sessionEnd, time: now, state: .info, text: e.reason))

        case .userPromptSubmit:
            if sessions[sid]?.title == nil { sessions[sid]?.title = e.prompt }
            agents[actor]?.status = .running
            addActivity(to: actor, Activity(kind: .prompt, time: now, state: .info, text: e.prompt))

        case .preToolUse:
            resolvePermissions(of: actor)
            agents[actor]?.status = .running
            addActivity(to: actor, Activity(kind: .tool, time: now, state: .running,
                                            toolName: e.toolName, toolUseId: e.toolUseId, text: e.toolSummary,
                                            fileChange: FileChange(toolName: e.toolName, toolInput: e.toolInput)))
            if e.toolName == "Agent" {
                pendingSpawns[sid, default: []].append(PendingSpawn(
                    toolUseId: e.toolUseId, parentKey: actor,
                    description: e.toolInput?["description"]?.stringValue,
                    subagentType: e.toolInput?["subagent_type"]?.stringValue))
            }

        case .postToolUse:
            resolvePermissions(of: actor)
            finishTool(of: actor, event: e, state: .ok, at: now)
            if let spawned = e.spawnedAgentId { confirmSpawn(agentId: spawned, parentKey: actor, event: e) }

        case .postToolUseFailure:
            resolvePermissions(of: actor)
            finishTool(of: actor, event: e, state: .failed, at: now)

        case .permissionRequest:
            agents[actor]?.status = .waiting
            // Também guardamos o arquivo aqui: dá para ver a mudança antes de aprovar.
            addActivity(to: actor, Activity(kind: .permission, time: now, state: .waiting,
                                            toolName: e.toolName, text: e.toolSummary,
                                            fileChange: FileChange(toolName: e.toolName, toolInput: e.toolInput)))

        case .permissionDenied:
            resolvePermissions(of: actor)
            agents[actor]?.status = .running

        case .notification:
            addActivity(to: actor, Activity(kind: .notification, time: now, state: .info, text: e.message))

        case .subagentStart:
            agents[actor]?.status = .running

        case .subagentStop:
            agents[actor]?.status = .ended
            agents[actor]?.endedAt = now
            agents[actor]?.lastMessage = e.lastAssistantMessage
            agents[actor]?.transcriptPath = e.agentTranscriptPath
            closeRunningTools(of: actor)

        case .stop:
            resolvePermissions(of: actor)
            agents[actor]?.status = .idle
            agents[actor]?.lastMessage = e.lastAssistantMessage
            if let text = e.lastAssistantMessage {
                addActivity(to: actor, Activity(kind: .message, time: now, state: .info, text: text))
            }

        case .unknown:
            break
        }
    }

    // MARK: Consultas (usadas pela interface)

    /// Projetos, os mais recentes primeiro.
    func sortedProjects() -> [ProjectState] {
        projects.values.sorted { $0.lastActivityAt > $1.lastActivityAt }
    }

    /// Sessões de um projeto, as mais recentes primeiro.
    func sessions(ofProject id: String) -> [SessionState] {
        (projects[id]?.sessionIds ?? []).compactMap { sessions[$0] }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// A situação mais urgente entre os agentes da sessão.
    func status(ofSession id: String) -> AgentStatus {
        guard let session = sessions[id], !session.ended else { return .ended }
        return nodeKeys(inSession: id).compactMap { agents[$0]?.status }.max() ?? .idle
    }

    func status(ofProject id: String) -> AgentStatus {
        (projects[id]?.sessionIds ?? []).map { status(ofSession: $0) }.max() ?? .ended
    }

    /// Agentes rodando ou esperando você, em sessões abertas.
    func activeAgents(inProject projectId: String? = nil) -> [AgentNode] {
        agents.values
            .filter { $0.status == .running || $0.status == .waiting }
            .filter { sessions[$0.sessionId]?.ended == false }
            .filter { projectId == nil || sessions[$0.sessionId]?.projectPath == projectId }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// Arquivos que o agente criou ou alterou, o mais recente primeiro.
    /// Conta só ferramentas que não falharam (uma edição que falhou não mudou nada).
    func changedFiles(ofAgent key: String) -> [ChangedFile] {
        guard let activities = agents[key]?.activities else { return [] }
        var latest: [String: Activity] = [:]
        var counts: [String: Int] = [:]
        for activity in activities where activity.kind == .tool && activity.state != .failed {
            guard let path = activity.fileChange?.filePath else { continue }
            latest[path] = activity            // as atividades estão em ordem: a última vence
            counts[path, default: 0] += 1
        }
        return latest.map { ChangedFile(path: $0.key, lastActivity: $0.value, changeCount: counts[$0.key] ?? 1) }
            .sorted { $0.lastActivity.time > $1.lastActivity.time }
    }

    /// A árvore da sessão "achatada" em linhas, na ordem de desenho.
    func treeRows(session id: String) -> [TreeRow] {
        var rows: [TreeRow] = []
        func visit(_ key: String, depth: Int, ancestorsLast: [Bool], isLast: Bool) {
            guard let node = agents[key] else { return }
            var prefix = ""
            if depth > 0 {
                prefix = ancestorsLast.dropFirst().map { $0 ? "   " : "│  " }.joined()
                prefix += isLast ? "└─ " : "├─ "
            }
            rows.append(TreeRow(node: node, depth: depth, prefix: prefix))
            for (i, child) in node.childKeys.enumerated() {
                visit(child, depth: depth + 1, ancestorsLast: ancestorsLast + [isLast],
                      isLast: i == node.childKeys.count - 1)
            }
        }
        visit(Self.mainKey(id), depth: 0, ancestorsLast: [], isLast: true)
        return rows
    }

    /// Todas as atividades da sessão, em ordem de tempo, com o agente que fez.
    func timeline(session id: String) -> [TimelineEntry] {
        nodeKeys(inSession: id)
            .compactMap { agents[$0] }
            .flatMap { node in node.activities.map { TimelineEntry(agent: node, activity: $0) } }
            .sorted { $0.activity.time < $1.activity.time }
    }

    /// As chaves de todos os agentes da sessão (principal + descendentes).
    func nodeKeys(inSession id: String) -> [String] {
        var keys: [String] = []
        var stack = [Self.mainKey(id)]
        while let key = stack.popLast() {
            guard let node = agents[key] else { continue }
            keys.append(key)
            stack.append(contentsOf: node.childKeys.reversed())
        }
        return keys
    }

    // MARK: Auxiliares

    /// Cria projeto, sessão e agente principal na primeira vez que aparecem.
    /// (O app pode abrir no meio de uma sessão: por isso não dependemos do SessionStart.)
    private mutating func ensureSession(for received: ReceivedEvent) {
        let e = received.event
        let now = received.receivedAt
        let path = e.cwd ?? "(sem pasta)"

        if sessions[e.sessionId] == nil {
            sessions[e.sessionId] = SessionState(id: e.sessionId, projectPath: path, pid: received.pid,
                                                 startedAt: now, lastActivityAt: now,
                                                 transcriptPath: e.transcriptPath)
            agents[Self.mainKey(e.sessionId)] = AgentNode(
                id: Self.mainKey(e.sessionId), agentId: nil, sessionId: e.sessionId,
                type: "Principal", status: .idle, startedAt: now, transcriptPath: e.transcriptPath)

            if projects[path] == nil {
                let name = URL(fileURLWithPath: path).lastPathComponent
                projects[path] = ProjectState(id: path, name: name.isEmpty ? path : name, lastActivityAt: now)
            }
            projects[path]?.sessionIds.append(e.sessionId)
        }

        sessions[e.sessionId]?.lastActivityAt = now
        if let pid = received.pid { sessions[e.sessionId]?.pid = pid }
        let projectPath = sessions[e.sessionId]?.projectPath ?? path
        projects[projectPath]?.lastActivityAt = now
    }

    /// Garante que o subagente exista e devolve a chave dele.
    /// Quem é o pai? A chamada `Agent` pendente mais antiga desta sessão (com o mesmo tipo).
    private mutating func ensureSubagent(agentId: String, event e: HookEvent, at now: Date) -> String {
        let sid = e.sessionId
        let key = Self.agentKey(sid, agentId)
        if agents[key] != nil { return key }

        var spawn: PendingSpawn?
        if var queue = pendingSpawns[sid], !queue.isEmpty {
            let index = queue.firstIndex { $0.subagentType == e.agentType } ?? 0
            spawn = queue.remove(at: index)
            pendingSpawns[sid] = queue
        }
        let parent = spawn?.parentKey ?? Self.mainKey(sid)

        // Número deste subagente entre os do mesmo tipo já existentes na sessão.
        let type = e.agentType ?? "subagente"
        let sameType = agents.values.filter { $0.sessionId == sid && !$0.isMain && $0.type == type }.count

        agents[key] = AgentNode(id: key, agentId: agentId, sessionId: sid, parentKey: parent,
                                type: type, description: spawn?.description,
                                status: .running, startedAt: now, ordinal: sameType + 1)
        agents[parent]?.childKeys.append(key)
        if let toolUseId = spawn?.toolUseId { markSpawn(toolUseId: toolUseId, in: parent, agentKey: key) }
        return key
    }

    /// O `PostToolUse` da ferramenta `Agent` confirma qual subagente ela criou.
    /// Se o vínculo provisório (pela ordem) estava errado, corrige aqui.
    private mutating func confirmSpawn(agentId: String, parentKey: String, event e: HookEvent) {
        let key = Self.agentKey(e.sessionId, agentId)
        guard agents[key] != nil else { return }

        if let oldParent = agents[key]?.parentKey, oldParent != parentKey {
            agents[oldParent]?.childKeys.removeAll { $0 == key }
            agents[parentKey]?.childKeys.append(key)
            agents[key]?.parentKey = parentKey
        }
        if let description = e.toolInput?["description"]?.stringValue {
            agents[key]?.description = description
        }
        if let toolUseId = e.toolUseId {
            markSpawn(toolUseId: toolUseId, in: parentKey, agentKey: key)
            pendingSpawns[e.sessionId]?.removeAll { $0.toolUseId == toolUseId }
        }
    }

    private mutating func markSpawn(toolUseId: String, in agentKey: String, agentKey child: String) {
        guard let i = agents[agentKey]?.activities.lastIndex(where: { $0.toolUseId == toolUseId }) else { return }
        agents[agentKey]?.activities[i].spawnedAgentKey = child
    }

    private mutating func addActivity(to key: String, _ activity: Activity) {
        agents[key]?.activities.append(activity)
        if let count = agents[key]?.activities.count, count > Self.maxActivitiesPerAgent {
            agents[key]?.activities.removeFirst(count - Self.maxActivitiesPerAgent)
        }
    }

    /// Fecha a atividade de ferramenta aberta pelo `PreToolUse` correspondente.
    private mutating func finishTool(of key: String, event e: HookEvent, state: Activity.State, at now: Date) {
        if let i = agents[key]?.activities.lastIndex(where: { $0.toolUseId != nil && $0.toolUseId == e.toolUseId }) {
            agents[key]?.activities[i].state = state
            agents[key]?.activities[i].durationMs = e.durationMs
            agents[key]?.activities[i].error = e.error
            // Se o PreToolUse não trouxe o arquivo (ou não deu para ler), tenta de novo.
            if agents[key]?.activities[i].fileChange == nil {
                agents[key]?.activities[i].fileChange = FileChange(toolName: e.toolName, toolInput: e.toolInput)
            }
        } else {
            // O app abriu depois do PreToolUse: registra mesmo assim.
            addActivity(to: key, Activity(kind: .tool, time: now, state: state, toolName: e.toolName,
                                          toolUseId: e.toolUseId, text: e.toolSummary,
                                          durationMs: e.durationMs, error: e.error,
                                          fileChange: FileChange(toolName: e.toolName, toolInput: e.toolInput)))
        }
    }

    /// Permissões pendentes deixam de estar pendentes quando o agente volta a agir.
    private mutating func resolvePermissions(of key: String) {
        guard let activities = agents[key]?.activities else { return }
        for i in activities.indices where activities[i].state == .waiting {
            agents[key]?.activities[i].state = .ok
        }
    }

    private mutating func closeRunningTools(of key: String) {
        guard let activities = agents[key]?.activities else { return }
        for i in activities.indices where activities[i].state == .running {
            agents[key]?.activities[i].state = .ok
        }
    }
}
