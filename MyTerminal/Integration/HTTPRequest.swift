import Foundation

/// Um pedido HTTP mínimo: só o que o nosso servidor precisa.
///
/// HTTP é texto. Um pedido tem este formato:
///
///     POST /event HTTP/1.1            ← linha de requisição: método, caminho, versão
///     Content-Length: 52              ← cabeçalhos: "Nome: valor"
///     X-MyTerminal-Token: 8f3a…
///                                     ← linha vazia: fim dos cabeçalhos
///     {"hook_event_name": …}          ← corpo (exatamente Content-Length bytes)
///
/// Cada linha termina com "\r\n" (padrão do HTTP).
nonisolated struct HTTPRequest: Sendable, Equatable {
    let method: String
    let path: String
    /// Nomes dos cabeçalhos guardados em minúsculas (HTTP não diferencia maiúsculas).
    let headers: [String: String]
    let body: Data

    func header(_ name: String) -> String? { headers[name.lowercased()] }

    /// O resultado de tentar ler os bytes recebidos até agora.
    enum ParseResult: Sendable, Equatable {
        /// Ainda faltam bytes: a rede entrega os dados em pedaços.
        case incomplete
        case complete(HTTPRequest)
        case invalid(String)
        case tooLarge
    }

    /// Tamanho máximo do bloco de cabeçalhos (proteção contra lixo infinito).
    static let maxHeaderSize = 16 * 1024

    /// Tenta montar um pedido a partir dos bytes recebidos.
    /// Função "pura": não faz rede nem guarda estado, por isso é fácil de testar.
    static func parse(_ data: Data, maxBodySize: Int) -> ParseResult {
        // 1. Procura o fim dos cabeçalhos (linha vazia).
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxHeaderSize ? .invalid("cabeçalho grande demais") : .incomplete
        }
        guard let head = String(data: data[data.startIndex..<headerEnd.lowerBound], encoding: .utf8) else {
            return .invalid("cabeçalho não é UTF-8")
        }

        // 2. Linha de requisição: "POST /event HTTP/1.1"
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/") else {
            return .invalid("linha de requisição inválida")
        }

        // 3. Cabeçalhos: "Nome: valor"
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid("cabeçalho inválido") }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }
        // Envio "em blocos" (chunked) não é usado pelo curl com -d; não suportamos.
        if headers["transfer-encoding"] != nil { return .invalid("transfer-encoding não suportado") }

        // 4. Corpo: exatamente Content-Length bytes depois da linha vazia.
        var length = 0
        if let raw = headers["content-length"] {
            guard let n = Int(raw), n >= 0 else { return .invalid("content-length inválido") }
            length = n
        }
        guard length <= maxBodySize else { return .tooLarge }   // recusa antes de receber tudo

        let bodyStart = headerEnd.upperBound
        guard data.endIndex - bodyStart >= length else { return .incomplete }

        return .complete(HTTPRequest(
            method: String(requestLine[0]),
            path: String(requestLine[1]),
            headers: headers,
            body: Data(data[bodyStart..<(bodyStart + length)])
        ))
    }
}

/// Uma resposta HTTP mínima, em texto simples.
nonisolated struct HTTPResponse: Sendable {
    let status: Int
    var body: String = ""

    private static let reasons = [
        200: "OK", 204: "No Content", 400: "Bad Request", 401: "Unauthorized",
        404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large",
    ]

    /// A resposta em bytes, pronta para enviar.
    var data: Data {
        let bodyData = Data(body.utf8)
        let lines = [
            "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Unknown")",
            "Content-Type: text/plain; charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Connection: close",   // uma conexão por pedido: simples e suficiente
        ]
        let head = lines.joined(separator: "\r\n") + "\r\n\r\n"   // linha vazia = fim dos cabeçalhos
        return Data(head.utf8) + bodyData
    }
}
