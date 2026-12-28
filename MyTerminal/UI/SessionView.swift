import SwiftUI

/// Coluna da direita (a maior): a sessão escolhida, como diagrama, timeline ou eventos crus.
struct SessionView: View {
    let model: AppModel

    enum Mode: String, CaseIterable, Identifiable {
        case diagram = "Diagrama", timeline = "Timeline", events = "Eventos"
        var id: Self { self }
    }
    @State private var mode: Mode = .diagram

    var body: some View {
        if let project = model.selectedProject, let session = model.selectedSession {
            VStack(spacing: 0) {
                SessionHeader(model: model, project: project, session: session, mode: $mode)
                Divider()
                switch mode {
                case .diagram: AgentGraphView(model: model, session: session)
                case .timeline: TimelineList(model: model, session: session)
                case .events: RawEventsList(events: model.recentEvents)
                }
            }
            .navigationTitle(project.name)
        } else {
            ContentUnavailableView("Selecione um projeto", systemImage: "sidebar.left")
        }
    }
}

/// Topo: qual sessão, desde quando, situação, troca de sessão e troca de visão.
private struct SessionHeader: View {
    let model: AppModel
    let project: ProjectState
    let session: SessionState
    @Binding var mode: SessionView.Mode

    var body: some View {
        let sessions = model.graph.sessions(ofProject: project.id)
        let status = model.graph.status(ofSession: session.id)

        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    StatusIcon(status: status)
                    Text(session.title ?? "Sessão sem pedido ainda")
                        .font(.headline).lineLimit(1)
                }
                HStack(spacing: 10) {
                    Label(Format.abbreviatedPath(project.id), systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle)
                        .help(project.id)
                    Text("início \(session.startedAt.formatted(date: .omitted, time: .standard))")
                    Text(status.label)
                    if let pid = session.pid { Text("PID \(pid)") }
                    Text("sessão \(session.id.prefix(8))").textSelection(.enabled)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if sessions.count > 1 {
                Menu("\(sessions.count) sessões") {
                    ForEach(sessions) { s in
                        Button("\(s.startedAt.formatted(date: .omitted, time: .shortened)) · \(s.title ?? String(s.id.prefix(8)))") {
                            model.selectSession(s.id)
                        }
                    }
                }
                .fixedSize()
            }
            Picker("Visão", selection: $mode) {
                ForEach(SessionView.Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(12)
    }
}

/// A timeline: tudo o que aconteceu na sessão, em ordem, com quem fez.
private struct TimelineList: View {
    let model: AppModel
    let session: SessionState

    var body: some View {
        List(model.graph.timeline(session: session.id)) { entry in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.activity.time, format: .dateTime.hour().minute().second())
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(entry.agent.displayName)
                    .font(.caption)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(entry.agent.isMain ? Color.secondary.opacity(0.15) : Color.accentColor.opacity(0.2),
                                in: Capsule())
                    .frame(minWidth: 70, alignment: .leading)
                Image(systemName: entry.activity.symbol).foregroundStyle(entry.activity.tint)
                Text(entry.activity.phrase(present: false)).bold()
                Text(entry.activity.shortText ?? "")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.selectedAgentKey = entry.agent.id }   // clicar abre o agente
        }
    }
}

/// Os eventos crus, como chegaram (útil para depurar).
private struct RawEventsList: View {
    let events: [ReceivedEvent]

    var body: some View {
        List(events) { received in
            let e = received.event
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(received.receivedAt, format: .dateTime.hour().minute().second())
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(e.rawName).font(.callout.bold())
                if let agentType = e.agentType { Text(agentType).font(.caption).foregroundStyle(.tint) }
                if let tool = e.toolName { Text(tool).font(.callout.monospaced()) }
                Text(e.toolSummary ?? "").font(.callout.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }
}
