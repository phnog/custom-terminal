import Foundation
import Testing
@testable import MyTerminal

/// Testes do leitor HTTP: sem rede, só bytes entrando e resultados saindo.
struct HTTPRequestTests {

    private let maxBody = 1024

    private func parse(_ raw: String) -> HTTPRequest.ParseResult {
        HTTPRequest.parse(Data(raw.utf8), maxBodySize: maxBody)
    }

    @Test func pedidoCompleto() throws {
        let result = parse("POST /event HTTP/1.1\r\nHost: x\r\nContent-Length: 5\r\nX-Token: abc\r\n\r\nhello")
        guard case .complete(let request) = result else {
            Issue.record("esperava .complete, veio \(result)"); return
        }
        #expect(request.method == "POST")
        #expect(request.path == "/event")
        #expect(String(decoding: request.body, as: UTF8.self) == "hello")
        // Nome do cabeçalho não diferencia maiúsculas.
        #expect(request.header("x-token") == "abc")
        #expect(request.header("X-TOKEN") == "abc")
    }

    @Test func pedidoSemCorpo() {
        guard case .complete(let request) = parse("GET /health HTTP/1.1\r\nHost: x\r\n\r\n") else {
            Issue.record("esperava .complete"); return
        }
        #expect(request.body.isEmpty)
    }

    @Test func cabecalhoAindaChegando() {
        #expect(parse("POST /event HTTP/1.1\r\nHost: x") == .incomplete)
    }

    @Test func corpoAindaChegando() {
        #expect(parse("POST /event HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc") == .incomplete)
    }

    @Test func chegaEmPedacos() {
        // A rede entrega em pedaços: o mesmo pedido, lido aos poucos.
        let full = "POST /event HTTP/1.1\r\nContent-Length: 4\r\n\r\nabcd"
        let half = String(full.prefix(full.count / 2))
        #expect(parse(half) == .incomplete)
        guard case .complete = parse(full) else { Issue.record("esperava .complete"); return }
    }

    @Test func corpoGrandeDemaisERecusadoAntes() {
        // Recusa só de olhar o Content-Length, sem esperar os 5000 bytes.
        #expect(parse("POST /event HTTP/1.1\r\nContent-Length: 5000\r\n\r\n") == .tooLarge)
    }

    @Test func linhaInvalida() {
        guard case .invalid = parse("LIXO\r\n\r\n") else { Issue.record("esperava .invalid"); return }
    }

    @Test func contentLengthInvalido() {
        guard case .invalid = parse("POST /event HTTP/1.1\r\nContent-Length: abc\r\n\r\n") else {
            Issue.record("esperava .invalid"); return
        }
    }

    @Test func respostaTemFormatoHTTP() {
        let text = String(decoding: HTTPResponse(status: 200, body: "ok").data, as: UTF8.self)
        #expect(text == "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
    }
}

/// Testes do token.
struct AuthTokenTests {

    @Test func tokenTem64CaracteresHex() {
        let token = AuthToken.generate()
        #expect(token.count == 64)
        #expect(token.allSatisfy { $0.isHexDigit })
        #expect(token != AuthToken.generate())   // aleatório
    }

    @Test func comparacao() {
        #expect(AuthToken.matches("abc", "abc"))
        #expect(!AuthToken.matches("abd", "abc"))
        #expect(!AuthToken.matches("ab", "abc"))
        #expect(!AuthToken.matches(nil, "abc"))
    }

    @Test func criaArquivoComPermissao600EReaproveita() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "myterminal-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = try AuthToken.loadOrCreate(in: dir)
        let second = try AuthToken.loadOrCreate(in: dir)
        #expect(first == second)   // não gera outro se já existe

        let attrs = try FileManager.default.attributesOfItem(atPath: dir.appending(path: "token").path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
    }
}
