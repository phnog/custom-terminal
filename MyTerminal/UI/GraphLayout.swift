import CoreGraphics

/// Calcula onde cada card do diagrama fica (de cima para baixo).
///
/// A ideia, em duas passadas:
///  1. De baixo para cima: a "largura" de cada agente é a soma das larguras
///     dos filhos (ou a largura de um card, se não tiver filhos).
///  2. De cima para baixo: cada agente fica centralizado sobre os filhos;
///     a altura (y) depende só da profundidade na árvore.
///
///              ┌─────────┐
///              │Principal│          profundidade 0
///              └────┬────┘
///         ┌─────────┼─────────┐
///     ┌───┴───┐ ┌───┴───┐ ┌───┴───┐  profundidade 1
///     │ Plan  │ │Explore│ │general│
///     └───────┘ └───────┘ └───────┘
nonisolated struct GraphLayout: Sendable {

    static let cardSize = CGSize(width: 220, height: 100)
    static let horizontalGap: CGFloat = 28
    static let verticalGap: CGFloat = 60
    static let padding: CGFloat = 40

    /// Uma linha ligando pai e filho (do meio de baixo do pai ao meio de cima do filho).
    struct Edge: Identifiable, Sendable {
        var id: String { childKey }
        let parentKey: String
        let childKey: String
        let from: CGPoint
        let to: CGPoint
    }

    /// Centro de cada card, pela chave do agente.
    let positions: [String: CGPoint]
    /// Ordem de desenho (pai antes dos filhos).
    let order: [String]
    let edges: [Edge]
    /// Tamanho total do desenho.
    let size: CGSize

    init(graph: AgentGraph, sessionId: String) {
        let card = Self.cardSize
        let root = AgentGraph.mainKey(sessionId)
        func children(_ key: String) -> [String] {
            (graph.agents[key]?.childKeys ?? []).filter { graph.agents[$0] != nil }
        }

        // Passada 1: largura de cada subárvore.
        var widths: [String: CGFloat] = [:]
        func measure(_ key: String) -> CGFloat {
            let kids = children(key)
            let kidsWidth = kids.map(measure).reduce(0, +) + Self.horizontalGap * CGFloat(max(kids.count - 1, 0))
            let width = max(card.width, kidsWidth)
            widths[key] = width
            return width
        }

        // Passada 2: posição de cada card.
        var positions: [String: CGPoint] = [:]
        var order: [String] = []
        var edges: [Edge] = []
        var maxDepth = 0
        @discardableResult
        func place(_ key: String, left: CGFloat, depth: Int) -> CGPoint {
            let width = widths[key] ?? card.width
            let center = CGPoint(x: left + width / 2,
                                 y: Self.padding + card.height / 2 + CGFloat(depth) * (card.height + Self.verticalGap))
            positions[key] = center
            order.append(key)
            maxDepth = max(maxDepth, depth)

            let kids = children(key)
            let kidsWidth = kids.compactMap { widths[$0] }.reduce(0, +) + Self.horizontalGap * CGFloat(max(kids.count - 1, 0))
            var cursor = left + (width - kidsWidth) / 2      // bloco de filhos centralizado
            for kid in kids {
                let kidCenter = place(kid, left: cursor, depth: depth + 1)
                edges.append(Edge(parentKey: key, childKey: kid,
                                  from: CGPoint(x: center.x, y: center.y + card.height / 2),
                                  to: CGPoint(x: kidCenter.x, y: kidCenter.y - card.height / 2)))
                cursor += (widths[kid] ?? card.width) + Self.horizontalGap
            }
            return center
        }

        var totalWidth: CGFloat = 0
        if graph.agents[root] != nil {
            totalWidth = measure(root)
            place(root, left: Self.padding, depth: 0)
        }

        self.positions = positions
        self.order = order
        self.edges = edges
        self.size = CGSize(
            width: totalWidth + Self.padding * 2,
            height: Self.padding * 2 + CGFloat(maxDepth + 1) * card.height + CGFloat(maxDepth) * Self.verticalGap
        )
    }
}
