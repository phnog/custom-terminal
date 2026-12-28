import Foundation

/// Sessões reais gravadas (em `Resources/Samples`): as da Fase 0 e uma com arquivos escritos e editados.
/// Usadas no menu "Demonstração" e nos testes automáticos.
nonisolated enum SampleSessions {

    static let names = ["subagentes", "permissoes", "arquivos"]

    /// Cada linha gravada pelo logger da Fase 0 é `{ts, ppid, …, event}`.
    private struct LoggedLine: Decodable {
        let ppid: Int32?
        let event: HookEvent
    }

    /// Lê uma sessão gravada e devolve os eventos na ordem.
    static func load(_ name: String, bundle: Bundle = .main) throws -> [ReceivedEvent] {
        guard let url = bundle.url(forResource: name, withExtension: "jsonl")
                ?? bundle.url(forResource: name, withExtension: "jsonl", subdirectory: "Samples") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).jsonl"])
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        return try text.split(separator: "\n").map { line in
            let logged = try JSONDecoder().decode(LoggedLine.self, from: Data(line.utf8))
            return ReceivedEvent(receivedAt: Date(), pid: logged.ppid, event: logged.event)
        }
    }
}
