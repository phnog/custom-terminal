import Foundation

/// Um evento enviado por um hook do Claude Code.
///
/// Os campos foram levantados na Fase 0 (ver `docs/hook-payloads.md`).
/// Só `hook_event_name` e `session_id` são obrigatórios; todo o resto é
/// opcional, porque cada tipo de evento traz um conjunto diferente.
nonisolated struct HookEvent: Decodable, Sendable {

    /// Os tipos de evento que o app conhece.
    /// `unknown` garante que um evento novo (de uma versão futura do
    /// Claude Code) não quebre o app: ele só é ignorado.
    enum Kind: String, Sendable {
        case sessionStart = "SessionStart"
        case sessionEnd = "SessionEnd"
        case userPromptSubmit = "UserPromptSubmit"
        case preToolUse = "PreToolUse"
        case postToolUse = "PostToolUse"
        case postToolUseFailure = "PostToolUseFailure"
        case permissionRequest = "PermissionRequest"
        case permissionDenied = "PermissionDenied"
        case notification = "Notification"
        case subagentStart = "SubagentStart"
        case subagentStop = "SubagentStop"
        case stop = "Stop"
        case unknown
    }

    // MARK: Campos comuns
    let kind: Kind
    let rawName: String              // nome original, útil para eventos `unknown`
    let sessionId: String
    let cwd: String?
    let transcriptPath: String?
    let promptId: String?            // agrupa tudo que veio de um mesmo pedido seu
    let model: String?
    let permissionMode: String?

    // MARK: Subagentes
    let agentId: String?             // presente quando a ação foi feita por um subagente
    let agentType: String?           // ex.: "Explore", "Plan"
    let agentTranscriptPath: String? // só em SubagentStop

    // MARK: Ferramentas
    let toolName: String?
    let toolUseId: String?
    let toolInput: JSONValue?
    let toolResponse: JSONValue?
    let durationMs: Double?
    let error: String?

    // MARK: Outros
    let prompt: String?              // UserPromptSubmit
    let lastAssistantMessage: String? // Stop / SubagentStop
    let message: String?             // Notification
    let source: String?              // SessionStart
    let reason: String?              // SessionEnd

    /// Mapeia os nomes do JSON (snake_case) para as propriedades (camelCase).
    private enum CodingKeys: String, CodingKey {
        case hookEventName = "hook_event_name"
        case sessionId = "session_id"
        case cwd
        case transcriptPath = "transcript_path"
        case promptId = "prompt_id"
        case model
        case permissionMode = "permission_mode"
        case agentId = "agent_id"
        case agentType = "agent_type"
        case agentTranscriptPath = "agent_transcript_path"
        case toolName = "tool_name"
        case toolUseId = "tool_use_id"
        case toolInput = "tool_input"
        case toolResponse = "tool_response"
        case durationMs = "duration_ms"
        case error
        case prompt
        case lastAssistantMessage = "last_assistant_message"
        case message
        case source
        case reason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        // Obrigatórios: sem eles o evento não serve pra nada.
        rawName = try c.decode(String.self, forKey: .hookEventName)
        kind = Kind(rawValue: rawName) ?? .unknown
        sessionId = try c.decode(String.self, forKey: .sessionId)

        // Opcionais e tolerantes: formato inesperado vira nil.
        cwd = c.lenient(.cwd)
        transcriptPath = c.lenient(.transcriptPath)
        promptId = c.lenient(.promptId)
        model = c.lenient(.model)
        permissionMode = c.lenient(.permissionMode)
        agentId = c.lenient(.agentId)
        agentType = c.lenient(.agentType)
        agentTranscriptPath = c.lenient(.agentTranscriptPath)
        toolName = c.lenient(.toolName)
        toolUseId = c.lenient(.toolUseId)
        toolInput = c.lenient(.toolInput)
        toolResponse = c.lenient(.toolResponse)
        durationMs = c.lenient(.durationMs)
        error = c.lenient(.error)
        prompt = c.lenient(.prompt)
        lastAssistantMessage = c.lenient(.lastAssistantMessage)
        message = c.lenient(.message)
        source = c.lenient(.source)
        reason = c.lenient(.reason)
    }

    /// Atalho: transforma os bytes JSON recebidos num `HookEvent`.
    static func decode(_ data: Data) throws -> HookEvent {
        try JSONDecoder().decode(HookEvent.self, from: data)
    }
}

// MARK: - Atalhos usados pela árvore e pela interface

nonisolated extension HookEvent {

    /// `true` se a ação foi feita por um subagente (e não pelo agente principal).
    var isFromSubagent: Bool { agentId != nil }

    /// No `PostToolUse` da ferramenta `Agent`, o id do subagente que ela criou.
    /// É isso que liga a chamada ao nó da árvore (ver Fase 0).
    var spawnedAgentId: String? {
        guard toolName == "Agent" else { return nil }
        return toolResponse?["agentId"]?.stringValue
    }

    /// Um resumo curto do que a ferramenta está fazendo, para mostrar na tela.
    var toolSummary: String? {
        guard let toolInput else { return nil }
        switch toolName {
        case "Bash": return toolInput["command"]?.stringValue
        case "Read", "Edit", "MultiEdit", "Write", "NotebookEdit": return toolInput["file_path"]?.stringValue
        case "Grep", "Glob": return toolInput["pattern"]?.stringValue
        case "Agent": return toolInput["description"]?.stringValue
        case "WebFetch": return toolInput["url"]?.stringValue
        case "WebSearch", "ToolSearch": return toolInput["query"]?.stringValue
        default: return nil
        }
    }
}

// MARK: - Decodificação tolerante

nonisolated private extension KeyedDecodingContainer {
    /// Tenta decodificar; se o campo não existir ou vier com tipo errado, devolve nil.
    func lenient<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}
