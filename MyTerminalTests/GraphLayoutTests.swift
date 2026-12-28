import CoreGraphics
import Foundation
import Testing
@testable import MyTerminal

/// Testa a posição dos cards no diagrama, usando a sessão real com 2 subagentes.
struct GraphLayoutTests {

    private func layout() throws -> (GraphLayout, AgentGraph, String) {
        var graph = AgentGraph()
        for e in try SampleSessions.load("subagentes") { graph.apply(e) }
        let sid = try #require(graph.sessions.keys.first)
        return (GraphLayout(graph: graph, sessionId: sid), graph, sid)
    }

    @Test func todosOsAgentesTemPosicao() throws {
        let (layout, _, _) = try layout()
        #expect(layout.positions.count == 3)
        #expect(layout.order.count == 3)
        #expect(layout.edges.count == 2)
    }

    @Test func filhosFicamAbaixoDoPaiENaMesmaAltura() throws {
        let (layout, graph, sid) = try layout()
        let root = try #require(layout.positions[AgentGraph.mainKey(sid)])
        let kids = try #require(graph.agents[AgentGraph.mainKey(sid)]).childKeys.compactMap { layout.positions[$0] }

        #expect(kids.count == 2)
        #expect(kids.allSatisfy { $0.y > root.y })
        #expect(kids[0].y == kids[1].y)
        // O pai fica centralizado sobre os filhos.
        #expect(abs(root.x - (kids[0].x + kids[1].x) / 2) < 0.5)
    }

    @Test func cardsNaoSeSobrepoem() throws {
        let (layout, _, _) = try layout()
        let w = GraphLayout.cardSize.width, h = GraphLayout.cardSize.height
        let rects = layout.positions.values.map { CGRect(x: $0.x - w / 2, y: $0.y - h / 2, width: w, height: h) }
        for i in rects.indices {
            for j in rects.indices where j > i {
                #expect(!rects[i].intersects(rects[j]))
            }
        }
    }

    @Test func tudoCabeNoTamanhoDoDesenho() throws {
        let (layout, _, _) = try layout()
        let bounds = CGRect(origin: .zero, size: layout.size)
        let w = GraphLayout.cardSize.width, h = GraphLayout.cardSize.height
        for p in layout.positions.values {
            #expect(bounds.contains(CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h)))
        }
    }

    @Test func linhasLigamBaseDoPaiAoTopoDoFilho() throws {
        let (layout, _, _) = try layout()
        let h = GraphLayout.cardSize.height
        for edge in layout.edges {
            let parent = try #require(layout.positions[edge.parentKey])
            let child = try #require(layout.positions[edge.childKey])
            #expect(edge.from.y == parent.y + h / 2)
            #expect(edge.to.y == child.y - h / 2)
        }
    }

    @Test func frasesSimples() {
        let reading = Activity(kind: .tool, time: Date(), state: .running, toolName: "Read",
                               text: "/Users/x/projeto/Core/AgentGraph.swift")
        #expect(reading.phrase(present: true) == "Lendo")
        #expect(reading.phrase(present: false) == "Leu")
        #expect(reading.shortText == "AgentGraph.swift")
        #expect(Activity.prettyToolName("mcp__github__create_issue") == "create issue (github)")
    }
}
