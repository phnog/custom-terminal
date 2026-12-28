import Foundation
import Testing
@testable import MyTerminal

/// Testa a decodificação usando os eventos REAIS capturados na Fase 0.
struct HookEventTests {

    // MARK: Utilitários

    /// Lê uma sessão gravada (em `MyTerminal/Resources/Samples`, dentro do app).
    private func loadSample(_ name: String) throws -> [HookEvent] {
        try SampleSessions.load(name.replacingOccurrences(of: ".jsonl", with: "")).map(\.event)
    }

    // MARK: Amostra com subagentes

    @Test func decodificaTodosOsEventosDeSubagentes() throws {
        let events = try loadSample("subagentes.jsonl")
        #expect(events.count == 16)
        #expect(events.allSatisfy { $0.kind != .unknown })
        #expect(events.first?.kind == .sessionStart)
        #expect(events.last?.kind == .sessionEnd)
    }

    @Test func identificaOsDoisSubagentes() throws {
        let events = try loadSample("subagentes.jsonl")
        let starts = events.filter { $0.kind == .subagentStart }

        #expect(starts.count == 2)
        #expect(starts.allSatisfy { $0.agentType == "Explore" && $0.agentId != nil })
    }

    @Test func acoesDeSubagenteTemAgentId() throws {
        let events = try loadSample("subagentes.jsonl")
        let subagentIds = Set(events.filter { $0.kind == .subagentStart }.compactMap(\.agentId))

        // Ferramentas que não são "Agent" foram executadas pelos subagentes.
        let subagentTools = events.filter { $0.kind == .preToolUse && $0.toolName != "Agent" }
        #expect(!subagentTools.isEmpty)
        for e in subagentTools {
            #expect(e.isFromSubagent)
            #expect(subagentIds.contains(e.agentId ?? ""))
        }
    }

    @Test func postToolUseDeAgentLigaAoSubagente() throws {
        let events = try loadSample("subagentes.jsonl")
        let subagentIds = Set(events.filter { $0.kind == .subagentStart }.compactMap(\.agentId))
        let spawned = events
            .filter { $0.kind == .postToolUse }
            .compactMap(\.spawnedAgentId)

        // Cada chamada Agent aponta para um subagente que realmente começou.
        #expect(Set(spawned) == subagentIds)
    }

    @Test func subagentStopTrazTranscript() throws {
        let events = try loadSample("subagentes.jsonl")
        let stops = events.filter { $0.kind == .subagentStop }
        #expect(stops.count == 2)
        #expect(stops.allSatisfy { $0.agentTranscriptPath?.hasSuffix(".jsonl") == true })
    }

    // MARK: Amostra com permissões

    @Test func decodificaPermissoes() throws {
        let events = try loadSample("permissoes.jsonl")
        let requests = events.filter { $0.kind == .permissionRequest }

        #expect(requests.count == 4)
        #expect(requests.allSatisfy { $0.toolName == "Bash" })
        #expect(requests.contains { $0.toolSummary?.hasPrefix("rm ") == true })
    }

    // MARK: Robustez

    @Test func eventoDesconhecidoNaoQuebra() throws {
        let json = #"{"hook_event_name":"EventoDoFuturo","session_id":"s1","campo_novo":42}"#
        let e = try HookEvent.decode(Data(json.utf8))
        #expect(e.kind == .unknown)
        #expect(e.rawName == "EventoDoFuturo")
    }

    @Test func campoComTipoErradoViraNil() throws {
        // `cwd` deveria ser texto; veio número. O evento continua válido.
        let json = #"{"hook_event_name":"Stop","session_id":"s1","cwd":123}"#
        let e = try HookEvent.decode(Data(json.utf8))
        #expect(e.kind == .stop)
        #expect(e.cwd == nil)
    }

    @Test func semSessionIdFalha() {
        let json = #"{"hook_event_name":"Stop"}"#
        #expect(throws: (any Error).self) { try HookEvent.decode(Data(json.utf8)) }
    }

    @Test func resumoDaFerramenta() throws {
        let json = #"{"hook_event_name":"PreToolUse","session_id":"s1","tool_name":"Read","tool_input":{"file_path":"src/a.ts"}}"#
        let e = try HookEvent.decode(Data(json.utf8))
        #expect(e.toolSummary == "src/a.ts")
    }
}
