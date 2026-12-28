import Network
import Testing
@testable import MyTerminal

/// Testes do estado geral do app.
@MainActor
struct MyTerminalTests {
    @Test func projetoCompila() {
        #expect(1 + 1 == 2)
    }

    @Test func mensagemAmigavelParaPortaOcupada() {
        let message = AppModel.friendlyMessage(for: NWError.posix(.EADDRINUSE))
        #expect(message.contains("já está em uso"))
        #expect(message.contains("outra cópia"))
    }
}
