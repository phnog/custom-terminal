import SwiftUI

/// Ícones, cores e formatos usados em várias telas (um só lugar para mudar o visual).

extension AgentStatus {
    var symbol: String {
        switch self {
        case .running: "circle.fill"
        case .waiting: "exclamationmark.triangle.fill"
        case .idle: "circle.dotted"
        case .ended: "checkmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .running: .green
        case .waiting: .orange
        case .idle, .ended: .secondary
        }
    }

    var label: String {
        switch self {
        case .running: "rodando"
        case .waiting: "esperando você"
        case .idle: "ocioso"
        case .ended: "encerrado"
        }
    }
}

/// A bolinha de status. Pulsa enquanto o agente está rodando.
struct StatusIcon: View {
    let status: AgentStatus

    var body: some View {
        Image(systemName: status.symbol)
            .foregroundStyle(status.color)
            .symbolEffect(.pulse, isActive: status == .running)
            .help(status.label)
    }
}

extension Activity {
    /// Ícone conforme o tipo de atividade (e a ferramenta, quando é uma).
    var symbol: String {
        switch kind {
        case .prompt: "text.bubble"
        case .message: "bubble.left"
        case .notification: "bell"
        case .permission: "hand.raised"
        case .sessionStart: "play.circle"
        case .sessionEnd: "stop.circle"
        case .tool:
            switch toolName {
            case "Bash": "terminal"
            case "Read": "doc.text"
            case "Edit", "MultiEdit", "Write", "NotebookEdit": "pencil"
            case "Grep", "Glob": "magnifyingglass"
            case "Agent": "person.2"
            case "WebFetch", "WebSearch": "globe"
            default: "wrench.and.screwdriver"
            }
        }
    }

    var tint: Color {
        switch state {
        case .running: .green
        case .failed: .red
        case .waiting: .orange
        case .ok, .info: .secondary
        }
    }

    /// A atividade em linguagem simples.
    /// `present: true` → "Lendo" (está fazendo agora); `false` → "Leu" (já fez).
    func phrase(present: Bool) -> String {
        switch kind {
        case .prompt: return "Você pediu"
        case .message: return present ? "Respondendo" : "Respondeu"
        case .notification: return "Aviso"
        case .permission:
            return (present ? "Esperando sua permissão" : "Pediu permissão") + " · \(Self.prettyToolName(toolName))"
        case .sessionStart: return "Sessão iniciada"
        case .sessionEnd: return "Sessão encerrada"
        case .tool:
            let verbs = Self.verbs[toolName ?? ""]
            let name = Self.prettyToolName(toolName)
            return present ? (verbs?.present ?? "Usando \(name)") : (verbs?.past ?? "Usou \(name)")
        }
    }

    /// O complemento curto da frase: só o nome do arquivo (em vez do caminho todo),
    /// o comando, a busca…
    var shortText: String? {
        guard let text, !text.isEmpty else { return nil }
        switch toolName {
        case "Read", "Edit", "MultiEdit", "Write", "NotebookEdit":
            return URL(fileURLWithPath: text).lastPathComponent
        default:
            return text
        }
    }

    /// Pedidos seus e respostas do agente: texto corrido, não código.
    var isConversation: Bool { kind == .prompt || kind == .message || kind == .notification }

    private static let verbs: [String: (present: String, past: String)] = [
        "Read": ("Lendo", "Leu"),
        "Edit": ("Editando", "Editou"),
        "NotebookEdit": ("Editando", "Editou"),
        "MultiEdit": ("Editando", "Editou"),
        "Write": ("Escrevendo", "Escreveu"),
        "Bash": ("Rodando o comando", "Rodou o comando"),
        "Grep": ("Buscando", "Buscou"),
        "Glob": ("Procurando arquivos", "Procurou arquivos"),
        "Agent": ("Criando um subagente", "Criou um subagente"),
        "WebFetch": ("Abrindo a página", "Abriu a página"),
        "WebSearch": ("Pesquisando na web", "Pesquisou na web"),
        "ToolSearch": ("Carregando ferramentas", "Carregou ferramentas"),
        "TodoWrite": ("Organizando tarefas", "Organizou tarefas"),
        "TaskCreate": ("Criando tarefa", "Criou tarefa"),
        "TaskUpdate": ("Atualizando tarefa", "Atualizou tarefa"),
        "Skill": ("Usando uma skill", "Usou uma skill"),
    ]

    /// "mcp__github__create_issue" → "create issue (github)"; outros ficam como estão.
    static func prettyToolName(_ name: String?) -> String {
        guard let name else { return "ferramenta" }
        let parts = name.components(separatedBy: "__")
        if parts.count >= 3, parts[0] == "mcp" {
            return "\(parts[2...].joined(separator: " ").replacingOccurrences(of: "_", with: " ")) (\(parts[1]))"
        }
        return name
    }
}

enum Format {
    /// 12s · 2m05s · 1h02m
    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        if s < 3600 { return String(format: "%dm%02ds", s / 60, s % 60) }
        return String(format: "%dh%02dm", s / 3600, (s % 3600) / 60)
    }

    /// "/Users/voce/Documents/x" → "~/Documents/x".
    /// `nonisolated`: é só texto, pode ser usado em qualquer thread (e nos testes).
    nonisolated static func abbreviatedPath(_ path: String, home: String = NSHomeDirectory()) -> String {
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    static func milliseconds(_ ms: Double) -> String {
        ms < 1000 ? "\(Int(ms))ms" : duration(ms / 1000)
    }
}

/// Duração de um agente: conta ao vivo enquanto roda; fixa quando termina.
struct AgentDuration: View {
    let node: AgentNode

    var body: some View {
        Group {
            if let end = node.endedAt {
                Text(Format.duration(end.timeIntervalSince(node.startedAt)))
            } else if node.status == .running || node.status == .waiting {
                Text(node.startedAt, style: .timer)
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}

/// Etiqueta pequena com o tipo do subagente ("Explore", "general-purpose"…).
struct TypeTag: View {
    let type: String

    var body: some View {
        Text(type)
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
            .foregroundStyle(.secondary)
    }
}
