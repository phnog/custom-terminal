import Foundation

/// O "segredo" compartilhado entre o app e o hook.
///
/// Qualquer programa do seu Mac consegue falar com 127.0.0.1. Para o servidor
/// aceitar um pedido, o pedido precisa trazer este token num cabeçalho.
/// O token fica em `~/.my_terminal/token`, legível só pelo seu usuário
/// (permissão 600), e o hook lê de lá.
nonisolated enum AuthToken {

    static let headerName = "X-MyTerminal-Token"

    /// `~/.my_terminal`: pasta de dados do app (token, logs).
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".my_terminal")
    }

    /// Lê o token existente ou cria um novo na primeira execução.
    static func loadOrCreate(in directory: URL = defaultDirectory) throws -> String {
        let fm = FileManager.default
        // 700 = só o dono pode entrar na pasta.
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])

        let file = directory.appending(path: "token")
        if let existing = try? String(contentsOf: file, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), existing.count == 64 {
            return existing
        }

        let token = generate()
        // Cria o arquivo já com permissão 600 (só o dono lê e escreve).
        guard fm.createFile(atPath: file.path, contents: Data(token.utf8),
                            attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return token
    }

    /// 32 bytes aleatórios em hexadecimal (64 caracteres).
    /// `SystemRandomNumberGenerator` usa o gerador seguro do sistema.
    static func generate() -> String {
        var rng = SystemRandomNumberGenerator()
        return (0..<32)
            .map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &rng)) }
            .joined()
    }

    /// Compara o token recebido com o esperado.
    /// Compara todos os caracteres, mesmo depois de achar uma diferença, para que
    /// o tempo de resposta não revele "quantos caracteres estavam certos".
    static func matches(_ received: String?, _ expected: String) -> Bool {
        guard let received else { return false }
        let a = Array(received.utf8), b = Array(expected.utf8)
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for i in a.indices { difference |= a[i] ^ b[i] }
        return difference == 0
    }
}
