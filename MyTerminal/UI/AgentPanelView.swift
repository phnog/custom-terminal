import AppKit
import SwiftUI

/// Painel da esquerda: o que o agente selecionado está fazendo (AGORA)
/// e o que ele já fez (ANTES), em frases simples. No meio, os ARQUIVOS que
/// ele criou ou alterou.
struct AgentPanelView: View {
    let model: AppModel

    var body: some View {
        if let node = model.selectedAgent {
            let current = node.currentActivity
            let past = node.activities.reversed().filter { $0.id != current?.id }
            let files = model.graph.changedFiles(ofAgent: node.id)
            // Abre a sheet para uma atividade que mexeu num arquivo.
            let open: (Activity) -> Void = { activity in
                guard let change = activity.fileChange else { return }
                model.presentedFile = FileSheetItem(activity: activity, change: change, agentName: node.displayName)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PanelHeader(node: node, model: model)
                    NowCard(node: node, current: current, open: open)

                    if !files.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel("Arquivos")
                            ForEach(files) { file in
                                FileRow(file: file) { open(file.lastActivity) }
                            }
                        }
                    }

                    if !past.isEmpty {
                        SectionLabel("Antes")
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(past) { activity in
                                PastRow(activity: activity, model: model, open: open)
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .sheet(item: Binding(get: { model.presentedFile }, set: { model.presentedFile = $0 })) { item in FileChangeSheet(item: item) }
        } else {
            ContentUnavailableView("Nenhum agente selecionado", systemImage: "cursorarrow.click.2",
                                   description: Text("Clique num agente no diagrama."))
        }
    }
}

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary).tracking(0.8)
    }
}

/// Nome, situação, duração, quem criou, transcript.
private struct PanelHeader: View {
    let node: AgentNode
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StatusIcon(status: node.status).font(.title2)
                Text(node.displayName).font(.title2.bold()).lineLimit(3)
                Spacer()
                AgentDuration(node: node)
            }
            HStack(spacing: 8) {
                if !node.isMain { TypeTag(type: node.type) }
                Text(node.status.label).font(.callout).foregroundStyle(node.status.color)
            }
            HStack(spacing: 12) {
                if let parent = node.parentKey.flatMap({ model.graph.agents[$0] }) {
                    Button("↑ criado por \(parent.displayName)") { model.selectedAgentKey = parent.id }
                        .buttonStyle(.link)
                }
                if !node.childKeys.isEmpty { Text("\(node.childKeys.count) subagentes") }
                Spacer()
                if let path = node.transcriptPath {
                    Button("Transcript", systemImage: "doc.text.magnifyingglass") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    .buttonStyle(.borderless)
                    .help("Mostrar o arquivo de transcript no Finder")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// O bloco grande "AGORA".
private struct NowCard: View {
    let node: AgentNode
    let current: Activity?
    let open: (Activity) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Agora")
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title)
                    .foregroundStyle(tint)
                    .symbolEffect(.pulse, isActive: node.status == .running)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline).font(.title3.bold())
                    if let detail {
                        Text(detail)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }
                    if let current {
                        Text("há \(current.time, style: .relative)")
                            .font(.caption).foregroundStyle(.tertiary)
                        if current.fileChange != nil {
                            FileLinkButton(activity: current) { open(current) }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.35)))
    }

    private var symbol: String {
        if let current { return current.symbol }
        switch node.status {
        case .running: return "brain"
        case .waiting: return "hand.raised"
        case .idle: return "moon.zzz"
        case .ended: return "checkmark.circle"
        }
    }

    private var tint: Color { current?.tint ?? node.status.color }

    private var headline: String {
        if let current { return current.phrase(present: true) }
        switch node.status {
        case .running: return "Pensando…"
        case .waiting: return "Esperando você"
        case .idle: return "Aguardando seu próximo pedido"
        case .ended: return "Terminou"
        }
    }

    private var detail: String? {
        if let current { return current.text }
        if node.status == .ended, let end = node.endedAt {
            return "em \(Format.duration(end.timeIntervalSince(node.startedAt)))"
        }
        return nil
    }
}

/// Uma linha do histórico "ANTES".
private struct PastRow: View {
    let activity: Activity
    let model: AppModel
    let open: (Activity) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: activity.symbol)
                .foregroundStyle(activity.state == .failed ? .red : .secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(activity.phrase(present: false)).fontWeight(.medium)
                    Spacer()
                    trailing
                }
                if let text = activity.isConversation ? activity.text : activity.shortText, !text.isEmpty {
                    Text(text)
                        .font(activity.isConversation ? .callout : .callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(activity.isConversation ? 5 : 2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(activity.text ?? "")
                }
                if activity.fileChange != nil {
                    FileLinkButton(activity: activity) { open(activity) }
                }
                if let error = activity.error {
                    Text(error).font(.caption).foregroundStyle(.red).lineLimit(3)
                }
                if let child = activity.spawnedAgentKey.flatMap({ model.graph.agents[$0] }) {
                    Button("abrir \(child.displayName) →") { model.selectedAgentKey = child.id }
                        .buttonStyle(.link).font(.caption)
                }
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder private var trailing: some View {
        HStack(spacing: 6) {
            if activity.state == .failed {
                Text("falhou").foregroundStyle(.red)
            } else if let ms = activity.durationMs {
                Text(Format.milliseconds(ms))
            }
            Text(activity.time, format: .dateTime.hour().minute().second())
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.tertiary)
    }
}

/// Link "ver arquivo" (Write) ou "ver mudanças" (Edit), com a contagem de linhas.
private struct FileLinkButton: View {
    let activity: Activity
    let action: () -> Void

    var body: some View {
        if let change = activity.fileChange {
            HStack(spacing: 6) {
                Button(change.kind == .write ? "ver arquivo" : "ver mudanças", action: action)
                    .buttonStyle(.link)
                LineCounts(added: change.addedLines, removed: change.kind == .edit ? change.removedLines : nil)
                if change.isTruncated {
                    Image(systemName: "scissors").foregroundStyle(.orange).help("conteúdo cortado")
                }
            }
            .font(.caption)
        }
    }
}

/// Uma linha da seção ARQUIVOS: ícone (criou/editou), nome, +N −M.
private struct FileRow: View {
    let file: ChangedFile
    let action: () -> Void

    var body: some View {
        if let change = file.change {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: change.kind == .write ? "doc.badge.plus" : "pencil")
                        .foregroundStyle(change.kind == .write ? .green : .blue)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(change.fileName).fontWeight(.medium).lineLimit(1)
                        Text(Format.abbreviatedPath(file.path))
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if file.changeCount > 1 {
                        Text("\(file.changeCount)×").font(.caption).foregroundStyle(.tertiary)
                    }
                    LineCounts(added: change.addedLines, removed: change.kind == .edit ? change.removedLines : nil)
                }
                .padding(.vertical, 4).padding(.horizontal, 8)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(change.kind == .write ? "Escreveu \(file.path)" : "Editou \(file.path)")
        }
    }
}
