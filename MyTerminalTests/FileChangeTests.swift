import Foundation
import Testing
@testable import MyTerminal

/// Testa o que fica guardado quando um agente escreve ou edita arquivos,
/// o diff por linhas e os nomes dos subagentes.
/// Os eventos são montados aqui mesmo, como strings JSON (sem ler arquivos).
struct FileChangeTests {

    // MARK: Ajudantes

    /// Transforma um dicionário em evento recebido.
    private func event(_ fields: [String: Any]) throws -> ReceivedEvent {
        var all: [String: Any] = ["session_id": "s1", "cwd": "/tmp/proj"]
        all.merge(fields) { _, new in new }
        let data = try JSONSerialization.data(withJSONObject: all)
        return ReceivedEvent(receivedAt: Date(), pid: nil, event: try HookEvent.decode(data))
    }

    private func pre(_ tool: String, _ input: Any, id: String = "t1", agent: String? = nil) throws -> ReceivedEvent {
        var fields: [String: Any] = ["hook_event_name": "PreToolUse", "tool_name": tool,
                                     "tool_use_id": id, "tool_input": input]
        if let agent { fields["agent_id"] = agent; fields["agent_type"] = "general-purpose" }
        return try event(fields)
    }

    private func post(_ tool: String, _ input: Any, id: String = "t1", failed: Bool = false) throws -> ReceivedEvent {
        try event(["hook_event_name": failed ? "PostToolUseFailure" : "PostToolUse", "tool_name": tool,
                   "tool_use_id": id, "tool_input": input])
    }

    private var mainKey: String { AgentGraph.mainKey("s1") }

    // MARK: Write / Edit / MultiEdit

    @Test func writeGuardaCaminhoEConteudo() throws {
        var g = AgentGraph()
        g.apply(try pre("Write", ["file_path": "/tmp/proj/README.md", "content": "# Oi\n\nlinha 2\n"]))

        let change = try #require(g.agents[mainKey]?.activities.last?.fileChange)
        #expect(change.kind == .write)
        #expect(change.filePath == "/tmp/proj/README.md")
        #expect(change.content == "# Oi\n\nlinha 2\n")
        #expect(change.addedLines == 3)
        #expect(change.isMarkdown)
        #expect(!change.isTruncated)
    }

    @Test func editGuardaOParAntigoNovo() throws {
        var g = AgentGraph()
        g.apply(try pre("Edit", ["file_path": "/tmp/proj/a.swift", "old_string": "let x = 1",
                                 "new_string": "let x = 2\nlet y = 3", "replace_all": true]))
        g.apply(try post("Edit", ["file_path": "/tmp/proj/a.swift", "old_string": "let x = 1",
                                  "new_string": "let x = 2\nlet y = 3"]))

        let activities = try #require(g.agents[mainKey]?.activities)
        #expect(activities.count == 1)                   // o Post fecha a mesma atividade
        let change = try #require(activities[0].fileChange)
        #expect(change.kind == .edit)
        #expect(change.edits == [FileChange.Edit(oldText: "let x = 1", newText: "let x = 2\nlet y = 3", replaceAll: true)])
        #expect(change.addedLines == 2)
        #expect(change.removedLines == 1)
    }

    @Test func multiEditGuardaVariosPares() throws {
        var g = AgentGraph()
        let input: [String: Any] = ["file_path": "/tmp/proj/b.txt", "edits": [
            ["old_string": "a", "new_string": "b"],
            ["old_string": "c", "new_string": "d"],
            ["old_string": 42],                           // inválido: é ignorado
        ]]
        g.apply(try pre("MultiEdit", input))

        let change = try #require(g.agents[mainKey]?.activities.last?.fileChange)
        #expect(change.edits.map(\.oldText) == ["a", "c"])
        #expect(change.edits.map(\.newText) == ["b", "d"])
        #expect(g.agents[mainKey]?.activities.last?.shortText == "b.txt")
    }

    @Test func postSemPreTambemGuarda() throws {
        // O app abriu no meio: só chega o PostToolUse.
        var g = AgentGraph()
        g.apply(try post("Write", ["file_path": "/tmp/proj/c.txt", "content": "oi"]))
        let activity = try #require(g.agents[mainKey]?.activities.last)
        #expect(activity.state == .ok)
        #expect(activity.fileChange?.content == "oi")
    }

    @Test func toolInputInvalidoNaoQuebra() throws {
        var g = AgentGraph()
        g.apply(try pre("Write", ["file_path": 123, "content": "x"], id: "a"))
        g.apply(try pre("Write", ["file_path": "/tmp/x"], id: "b"))               // sem content
        g.apply(try pre("Edit", ["file_path": "/tmp/x", "old_string": "a"], id: "c"))  // sem new_string
        g.apply(try pre("MultiEdit", ["file_path": "/tmp/x", "edits": "nada"], id: "d"))
        g.apply(try pre("Write", "não é objeto", id: "e"))
        g.apply(try pre("Read", ["file_path": "/tmp/x"], id: "f"))                // não é escrita

        let activities = try #require(g.agents[mainKey]?.activities)
        #expect(activities.count == 6)
        #expect(activities.allSatisfy { $0.fileChange == nil })
        #expect(g.changedFiles(ofAgent: mainKey).isEmpty)
    }

    @Test func textoGrandeECortadoEMarcado() throws {
        let big = String(repeating: "é", count: FileChange.maxTextBytes)   // 2 bytes cada: o dobro do limite
        let change = try #require(FileChange(toolName: "Write",
                                             toolInput: .object(["file_path": .string("/tmp/g.txt"),
                                                                 "content": .string(big)])))
        #expect(change.isTruncated)
        let content = try #require(change.content)
        #expect(content.utf8.count <= FileChange.maxTextBytes)
        #expect(content.allSatisfy { $0 == "é" })      // não quebrou caractere no meio

        let small = FileChange(toolName: "Write", toolInput: .object(["file_path": .string("/tmp/p.txt"),
                                                                       "content": .string("ok")]))
        #expect(small?.isTruncated == false)
    }

    // MARK: Arquivos alterados por agente

    @Test func listaArquivosAlteradosPorAgente() throws {
        var g = AgentGraph()
        g.apply(try pre("Write", ["file_path": "/tmp/proj/a.md", "content": "1"], id: "1"))
        g.apply(try pre("Edit", ["file_path": "/tmp/proj/b.swift", "old_string": "x", "new_string": "y"], id: "2"))
        g.apply(try pre("Edit", ["file_path": "/tmp/proj/a.md", "old_string": "1", "new_string": "2"], id: "3"))
        // Uma edição que falhou não conta.
        g.apply(try pre("Edit", ["file_path": "/tmp/proj/z.txt", "old_string": "x", "new_string": "y"], id: "4"))
        g.apply(try post("Edit", ["file_path": "/tmp/proj/z.txt", "old_string": "x", "new_string": "y"],
                         id: "4", failed: true))
        // Um subagente mexe em outro arquivo: não aparece no principal.
        g.apply(try pre("Write", ["file_path": "/tmp/proj/sub.txt", "content": "s"], id: "5", agent: "x1"))

        let files = g.changedFiles(ofAgent: mainKey)
        #expect(Set(files.map(\.path)) == ["/tmp/proj/a.md", "/tmp/proj/b.swift"])
        let a = try #require(files.first { $0.path == "/tmp/proj/a.md" })
        #expect(a.changeCount == 2)
        #expect(a.change?.kind == .edit)                 // a última mudança foi a edição
        #expect(a.lastActivity.toolUseId == "3")

        let subFiles = g.changedFiles(ofAgent: AgentGraph.agentKey("s1", "x1"))
        #expect(subFiles.map(\.path) == ["/tmp/proj/sub.txt"])
    }

    // MARK: Diff

    @Test func diffMarcaLinhasNosLugaresCertos() {
        let old = "a\nb\nc\nd\n"
        let new = "a\nB\nc\nd\ne\n"
        let lines = LineDiff.compute(old: old, new: new)

        #expect(lines.map(\.kind) == [.same, .removed, .added, .same, .same, .added])
        #expect(lines.map(\.text) == ["a", "b", "B", "c", "d", "e"])
        // Números de linha: removida só tem o antigo; adicionada só o novo.
        #expect(lines[1].oldNumber == 2 && lines[1].newNumber == nil)
        #expect(lines[2].oldNumber == nil && lines[2].newNumber == 2)
        #expect(lines[5].newNumber == 5)
        #expect(lines.map(\.id) == Array(0..<6))

        let counts = LineDiff.counts(lines)
        #expect(counts.added == 2)
        #expect(counts.removed == 1)
    }

    @Test func diffDeTextosIguaisEVazios() {
        #expect(LineDiff.compute(old: "x\ny", new: "x\ny").allSatisfy { $0.kind == .same })
        #expect(LineDiff.compute(old: "", new: "").isEmpty)
        #expect(LineDiff.compute(old: "", new: "a\nb").map(\.kind) == [.added, .added])
        #expect(LineDiff.compute(old: "a\nb", new: "").map(\.kind) == [.removed, .removed])
        #expect(LineDiff.lines(of: "a\r\nb\n") == ["a", "b"])
    }

    // MARK: Caminho abreviado e Markdown

    @Test func caminhoComTil() {
        #expect(Format.abbreviatedPath("/Users/ana/Documents/x", home: "/Users/ana") == "~/Documents/x")
        #expect(Format.abbreviatedPath("/Users/ana", home: "/Users/ana") == "~")
        #expect(Format.abbreviatedPath("/Users/anabela/x", home: "/Users/ana") == "/Users/anabela/x")
        #expect(Format.abbreviatedPath("/tmp/x", home: "/Users/ana") == "/tmp/x")
    }

    @Test func markdownViraBlocos() {
        let md = "# Título\n\nlinha 1\nlinha 2\n\n- item\n  1. sub\n- [x] feito\n\n```swift\nlet a = 1\n```\n> citação\n---\n| a | b |"
        let blocks = MarkdownParser.parse(md)
        #expect(blocks == [
            .heading(level: 1, text: "Título"),
            .paragraph("linha 1\nlinha 2"),
            .listItem(marker: "•", text: "item", indent: 0),
            .listItem(marker: "1.", text: "sub", indent: 1),
            .listItem(marker: "☑", text: "feito", indent: 0),
            .code(language: "swift", text: "let a = 1"),
            .quote("citação"),
            .rule,
            .table("| a | b |"),
        ])
    }

    // MARK: Nomes dos subagentes

    private func spawn(_ id: String, agent: String, description: String?) throws -> [ReceivedEvent] {
        var input: [String: Any] = ["subagent_type": "general-purpose", "prompt": "faça algo"]
        if let description { input["description"] = description }
        return [
            try event(["hook_event_name": "PreToolUse", "tool_name": "Agent", "tool_use_id": id, "tool_input": input]),
            try event(["hook_event_name": "SubagentStart", "agent_id": agent, "agent_type": "general-purpose"]),
        ]
    }

    @Test func subagentesComDescricaoUsamADescricao() throws {
        var g = AgentGraph()
        for e in try spawn("a1", agent: "x1", description: "Escrever o README") + spawn("a2", agent: "x2", description: "Criar o frontend") {
            g.apply(e)
        }
        let one = try #require(g.agents[AgentGraph.agentKey("s1", "x1")])
        let two = try #require(g.agents[AgentGraph.agentKey("s1", "x2")])
        #expect(one.displayName == "Escrever o README")
        #expect(two.displayName == "Criar o frontend")
        #expect(one.type == "general-purpose" && two.type == "general-purpose")
        #expect(g.agents[mainKey]?.displayName == "Principal")
    }

    @Test func subagentesSemDescricaoGanhamNumero() throws {
        var g = AgentGraph()
        for e in try spawn("a1", agent: "x1", description: nil) + spawn("a2", agent: "x2", description: nil) {
            g.apply(e)
        }
        #expect(g.agents[AgentGraph.agentKey("s1", "x1")]?.displayName == "general-purpose #1")
        #expect(g.agents[AgentGraph.agentKey("s1", "x2")]?.displayName == "general-purpose #2")
        #expect(g.agents[mainKey]?.displayName == "Principal")
    }
}
