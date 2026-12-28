import Foundation
import Testing
@testable import MyTerminal

/// Testa a montagem da árvore com as sessões REAIS da Fase 0.
struct AgentGraphTests {

    private func graph(from names: String...) throws -> AgentGraph {
        var graph = AgentGraph()
        for name in names {
            for event in try SampleSessions.load(name) { graph.apply(event) }
        }
        return graph
    }

    // MARK: Sessão com subagentes

    @Test func criaUmProjetoComUmaSessao() throws {
        let g = try graph(from: "subagentes")
        #expect(g.projects.count == 1)
        #expect(g.sortedProjects().first?.name == "spike-project")
        #expect(g.sessions.count == 1)
    }

    @Test func principalTemDoisSubagentesExplore() throws {
        let g = try graph(from: "subagentes")
        let session = try #require(g.sessions.values.first)
        let main = try #require(g.agents[session.mainKey])

        #expect(main.isMain)
        #expect(main.childKeys.count == 2)
        let children = main.childKeys.compactMap { g.agents[$0] }
        #expect(children.allSatisfy { $0.type == "Explore" })
        #expect(children.allSatisfy { $0.parentKey == main.id })
    }

    @Test func subagentesRecebemADescricaoDaChamada() throws {
        let g = try graph(from: "subagentes")
        let descriptions = Set(g.agents.values.compactMap(\.description))
        #expect(descriptions.contains { $0.contains("auth.js") })
        #expect(descriptions.contains { $0.contains("check.js") })
    }

    @Test func acoesFicamNoSubagenteCerto() throws {
        let g = try graph(from: "subagentes")
        for sub in g.agents.values where !sub.isMain {
            // Cada subagente usou ferramentas, e todas terminaram.
            let tools = sub.activities.filter { $0.kind == .tool }
            #expect(!tools.isEmpty)
            #expect(tools.allSatisfy { $0.state == .ok })
            #expect(sub.status == .ended)
            #expect(sub.transcriptPath?.hasSuffix(".jsonl") == true)
        }
        // O principal NÃO tem as ferramentas dos filhos (Read/Bash), só as dele.
        let main = try #require(g.agents.values.first { $0.isMain })
        #expect(!main.activities.contains { $0.toolName == "Read" })
    }

    @Test func chamadaAgentApontaParaOFilho() throws {
        let g = try graph(from: "subagentes")
        let main = try #require(g.agents.values.first { $0.isMain })
        let spawns = main.activities.filter { $0.toolName == "Agent" }
        #expect(spawns.count == 2)
        #expect(Set(spawns.compactMap(\.spawnedAgentKey)) == Set(main.childKeys))
    }

    @Test func sessaoEncerrada() throws {
        let g = try graph(from: "subagentes")
        let session = try #require(g.sessions.values.first)
        #expect(session.ended)
        #expect(g.status(ofSession: session.id) == .ended)
        #expect(g.activeAgents().isEmpty)
        #expect(session.title?.contains("Explore") == true)   // o primeiro pedido vira título
        #expect(session.pid != nil)
    }

    @Test func linhasDaArvore() throws {
        let g = try graph(from: "subagentes")
        let session = try #require(g.sessions.values.first)
        let rows = g.treeRows(session: session.id)
        #expect(rows.count == 3)
        #expect(rows[0].node.isMain && rows[0].prefix == "")
        #expect(rows[1].prefix == "├─ ")
        #expect(rows[2].prefix == "└─ ")
    }

    @Test func timelineEmOrdem() throws {
        let g = try graph(from: "subagentes")
        let session = try #require(g.sessions.values.first)
        let times = g.timeline(session: session.id).map(\.activity.time)
        #expect(times == times.sorted())
    }

    // MARK: Ao vivo: estados no meio da sessão

    @Test func ficaRodandoEnquantoSubagenteTrabalha() throws {
        let events = try SampleSessions.load("subagentes")
        var g = AgentGraph()
        // Para logo depois do primeiro SubagentStart.
        let cut = try #require(events.firstIndex { $0.event.kind == .subagentStart })
        for e in events[...cut] { g.apply(e) }

        let sid = try #require(g.sessions.keys.first)
        #expect(g.status(ofSession: sid) == .running)
        #expect(g.activeAgents().contains { $0.type == "Explore" })
    }

    @Test func permissaoDeixaEsperandoVoce() throws {
        let events = try SampleSessions.load("permissoes")
        var g = AgentGraph()
        let cut = try #require(events.firstIndex { $0.event.kind == .permissionRequest })
        for e in events[...cut] { g.apply(e) }

        let session = try #require(g.sessions.values.first)
        let main = try #require(g.agents[session.mainKey])
        #expect(main.status == .waiting)
        #expect(main.currentActivity?.kind == .permission)
        #expect(g.status(ofProject: session.projectPath) == .waiting)
    }

    @Test func duasSessoesNoMesmoProjeto() throws {
        let g = try graph(from: "subagentes", "permissoes")
        #expect(g.projects.count == 1)
        let project = try #require(g.sortedProjects().first)
        #expect(g.sessions(ofProject: project.id).count == 2)
    }

    // MARK: Robustez

    @Test func appAbertoNoMeioDaSessao() throws {
        // Chega uma ação de subagente sem SessionStart nem SubagentStart antes.
        let json = #"{"hook_event_name":"PreToolUse","session_id":"s9","cwd":"/tmp/proj","agent_id":"x1","agent_type":"Plan","tool_name":"Read","tool_use_id":"t1","tool_input":{"file_path":"a.txt"}}"#
        var g = AgentGraph()
        g.apply(ReceivedEvent(receivedAt: Date(), pid: nil, event: try HookEvent.decode(Data(json.utf8))))

        let sub = try #require(g.agents[AgentGraph.agentKey("s9", "x1")])
        #expect(sub.type == "Plan")
        #expect(sub.parentKey == AgentGraph.mainKey("s9"))   // sem pista do pai: fica sob o principal
        #expect(sub.currentActivity?.text == "a.txt")
        #expect(g.projects["/tmp/proj"]?.name == "proj")
    }
}
