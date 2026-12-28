import Foundation

/// Representa qualquer valor JSON.
///
/// Usado nos campos cujo formato muda de ferramenta para ferramenta,
/// como `tool_input` (Bash tem `command`, Read tem `file_path`, …).
///
/// `nonisolated`: o projeto usa o MainActor por padrão (tudo roda na thread
/// da interface). Modelos de dados não precisam disso, então liberamos para
/// que possam ser decodificados em qualquer thread (ex.: no servidor local).
nonisolated enum JSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // A ordem importa: tentamos cada tipo até um funcionar.
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    /// Acessa um campo de um objeto: `toolInput?["command"]`.
    subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    /// O valor como texto, se for uma string.
    var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }
}
