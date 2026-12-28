import SwiftUI

/// Coluna da esquerda: projetos e agentes ativos + estado do servidor embaixo.
struct SidebarView: View {
    let model: AppModel

    var body: some View {
        let projects = model.graph.sortedProjects()
        let active = model.graph.activeAgents()

        // A seleção da lista passa pelo `selectProject`, que também escolhe
        // a sessão mais recente e o agente principal.
        let selection = Binding(
            get: { model.selectedProjectId },
            set: { model.selectProject($0) }
        )

        List(selection: selection) {
            Section("Projetos") {
                ForEach(projects) { project in
                    ProjectRow(project: project, graph: model.graph)
                        .tag(project.id)
                }
            }

            if !active.isEmpty {
                Section("Agentes ativos") {
                    ForEach(active) { node in
                        Button { model.selectAgent(node) } label: {
                            ActiveAgentRow(node: node, graph: model.graph)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay {
            if projects.isEmpty {
                ContentUnavailableView {
                    Label("Nenhum projeto", systemImage: "folder")
                } description: {
                    Text("Os projetos aparecem quando o Claude Code manda eventos.\nPara ver um exemplo: menu Demonstração → Reproduzir sessões (⇧⌘D).")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            ServerStatusBar(status: model.serverStatus, total: model.totalEvents)
        }
    }
}

private struct ProjectRow: View {
    let project: ProjectState
    let graph: AgentGraph

    var body: some View {
        let status = graph.status(ofProject: project.id)
        let activeCount = graph.activeAgents(inProject: project.id).count

        HStack(spacing: 8) {
            StatusIcon(status: status)
            VStack(alignment: .leading, spacing: 1) {
                // Nome da pasta em destaque…
                Text(project.name).fontWeight(.medium).lineLimit(1)
                // …e embaixo o status (se tiver) + o caminho com "~", cortado no meio.
                HStack(spacing: 4) {
                    if status == .waiting {
                        Text("aguarda você ·").foregroundStyle(.orange).fixedSize()
                    } else if status == .ended {
                        Text("sem sessão ativa ·").foregroundStyle(.tertiary).fixedSize()
                    }
                    Text(Format.abbreviatedPath(project.id))
                        .foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                .font(.caption)
            }
            Spacer()
            if activeCount > 0 {
                Text("\(activeCount)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(.green.opacity(0.2), in: Capsule())
            }
        }
        .help(project.id)   // caminho completo ao passar o mouse
    }
}

private struct ActiveAgentRow: View {
    let node: AgentNode
    let graph: AgentGraph

    var body: some View {
        let projectName = graph.sessions[node.sessionId]
            .flatMap { graph.projects[$0.projectPath]?.name } ?? ""

        HStack(spacing: 8) {
            StatusIcon(status: node.status)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(projectName) · \(node.displayName)").lineLimit(1)
                if let current = node.currentActivity {
                    Text(current.phrase(present: true) + (current.shortText.map { " " + $0 } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .contentShape(Rectangle())
    }
}

/// Rodapé: servidor no ar? quantos eventos chegaram?
private struct ServerStatusBar: View {
    let status: AppModel.ServerStatus
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).lineLimit(2)
            Spacer()
            Text("\(total) eventos").foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private var color: Color {
        switch status {
        case .running: .green
        case .starting: .yellow
        case .failed: .red
        case .stopped: .gray
        }
    }

    private var text: String {
        switch status {
        case .running(let port): "Ouvindo :\(port)"
        case .starting: "Iniciando…"
        case .failed(let message): message
        case .stopped: "Servidor parado"
        }
    }
}
