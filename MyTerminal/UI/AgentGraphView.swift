import SwiftUI

/// O diagrama da sessão: um card por agente, ligados por linhas.
///
/// - Clique num card para abrir o agente no painel da esquerda.
/// - Pinça no trackpad (ou os botões no canto) para dar zoom; arraste a rolagem para mover.
/// - Linhas de agentes rodando ficam tracejadas e "andando".
struct AgentGraphView: View {
    let model: AppModel
    let session: SessionState

    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        let layout = GraphLayout(graph: model.graph, sessionId: session.id)
        let scale = min(max(zoom * pinch, 0.4), 2)

        GeometryReader { viewport in
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    DotGrid()
                    EdgesLayer(layout: layout, graph: model.graph)
                    ForEach(layout.order, id: \.self) { key in
                        if let node = model.graph.agents[key], let center = layout.positions[key] {
                            AgentCard(node: node, isSelected: model.selectedAgentKey == key,
                                      filesCount: model.graph.changedFiles(ofAgent: key).count)
                                .position(center)
                                .onTapGesture { model.selectedAgentKey = key }
                        }
                    }
                }
                .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: layout.size.width * scale, height: layout.size.height * scale, alignment: .topLeading)
                // Centraliza quando o desenho é menor que a tela.
                .frame(minWidth: viewport.size.width, minHeight: viewport.size.height)
            }
        }
        .gesture(
            MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in zoom = min(max(zoom * value.magnification, 0.4), 2) }
        )
        .overlay(alignment: .bottomTrailing) { ZoomControls(zoom: $zoom) }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// Um card de agente.
private struct AgentCard: View {
    let node: AgentNode
    let isSelected: Bool
    /// Quantos arquivos o agente criou ou alterou (0 = não mostra o indicador).
    let filesCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Linha 1: situação, tipo, arquivos alterados, duração.
            HStack(spacing: 6) {
                StatusIcon(status: node.status)
                if node.isMain {
                    Text("agente principal").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    TypeTag(type: node.type)
                }
                Spacer(minLength: 4)
                if filesCount > 0 {
                    Label("\(filesCount)", systemImage: "doc.text")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("\(filesCount) arquivo(s) criado(s) ou alterado(s)")
                }
                AgentDuration(node: node)
            }
            // Linha 2: o nome (a descrição do que ele foi fazer).
            Text(node.displayName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2).truncationMode(.tail)
                .help(node.displayName)

            Spacer(minLength: 0)

            if let current = node.currentActivity {
                Label {
                    Text(current.phrase(present: true) + (current.shortText.map { " " + $0 } ?? ""))
                } icon: {
                    Image(systemName: current.symbol)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(current.tint)
                .lineLimit(1).truncationMode(.middle)
            } else {
                Text(idleLine).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(10)
        .frame(width: GraphLayout.cardSize.width, height: GraphLayout.cardSize.height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(.background)
                .shadow(color: .black.opacity(isSelected ? 0.25 : 0.1), radius: isSelected ? 8 : 3, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(borderColor, lineWidth: isSelected ? 3 : 1.5)
        }
        .opacity(node.status == .ended ? 0.7 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .animation(.easeInOut(duration: 0.25), value: node.status)
    }

    private var borderColor: Color {
        if isSelected { return .accentColor }
        switch node.status {
        case .running: return .green
        case .waiting: return .orange
        case .idle, .ended: return .secondary.opacity(0.4)
        }
    }

    private var idleLine: String {
        let actions = node.activities.filter { $0.kind == .tool }.count
        switch node.status {
        case .ended: return "✓ terminou · \(actions) ações"
        case .idle: return "aguardando seu próximo pedido"
        case .running: return "pensando…"
        case .waiting: return "esperando você"
        }
    }
}

/// As linhas entre os cards. Linha de agente rodando = tracejada e animada.
private struct EdgesLayer: View {
    let layout: GraphLayout
    let graph: AgentGraph

    var body: some View {
        let anyRunning = layout.edges.contains { graph.agents[$0.childKey]?.status == .running }

        TimelineView(.animation(minimumInterval: 1 / 30, paused: !anyRunning)) { timeline in
            let phase = CGFloat(timeline.date.timeIntervalSinceReferenceDate * 24)
                .truncatingRemainder(dividingBy: 12)
            Canvas { context, _ in
                for edge in layout.edges {
                    let path = Self.elbow(from: edge.from, to: edge.to)
                    switch graph.agents[edge.childKey]?.status {
                    case .running:
                        context.stroke(path, with: .color(.green),
                                       style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6], dashPhase: -phase))
                    case .waiting:
                        context.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 2, dash: [3, 4]))
                    default:
                        context.stroke(path, with: .color(Color.secondary.opacity(0.45)), lineWidth: 1.5)
                    }
                }
            }
        }
    }

    /// Linha em "cotovelo": desce, anda para o lado, desce de novo.
    static func elbow(from a: CGPoint, to b: CGPoint) -> Path {
        let midY = a.y + (b.y - a.y) / 2
        return Path { p in
            p.move(to: a)
            p.addLine(to: CGPoint(x: a.x, y: midY))
            p.addLine(to: CGPoint(x: b.x, y: midY))
            p.addLine(to: b)
        }
    }
}

/// Fundo pontilhado, estilo "quadro de desenho".
private struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 20
            for x in stride(from: spacing, to: size.width, by: spacing) {
                for y in stride(from: spacing, to: size.height, by: spacing) {
                    context.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                                 with: .color(Color.secondary.opacity(0.18)))
                }
            }
        }
    }
}

private struct ZoomControls: View {
    @Binding var zoom: CGFloat

    var body: some View {
        HStack(spacing: 2) {
            Button { zoom = max(zoom - 0.2, 0.4) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("Diminuir zoom")
            Button { zoom = 1 } label: { Text("\(Int(zoom * 100))%").monospacedDigit().frame(minWidth: 40) }
                .help("Voltar para 100%")
            Button { zoom = min(zoom + 0.2, 2) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("Aumentar zoom")
        }
        .buttonStyle(.borderless)
        .padding(6)
        .background(.regularMaterial, in: Capsule())
        .padding(12)
    }
}
