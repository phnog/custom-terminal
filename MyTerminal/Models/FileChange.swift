import Foundation

/// O que um agente escreveu ou editou num arquivo.
///
/// Vem do `tool_input` das ferramentas `Write`, `Edit` e `MultiEdit`.
/// Guardamos o texto para a interface mostrar o arquivo escrito ou o diff.
nonisolated struct FileChange: Sendable, Equatable {

    enum Kind: Sendable, Equatable {
        case write   // criou/reescreveu o arquivo inteiro
        case edit    // trocou trechos (Edit ou MultiEdit)
    }

    /// Um par "texto antigo → texto novo" de uma edição.
    struct Edit: Sendable, Equatable {
        var oldText: String
        var newText: String
        var replaceAll = false
    }

    let kind: Kind
    let filePath: String
    /// Conteúdo completo (só no `Write`).
    var content: String?
    /// Os pares de edição (no `Edit` é um só; no `MultiEdit`, vários).
    var edits: [Edit] = []
    /// `true` se algum texto passou do limite e foi cortado.
    var isTruncated = false
    /// Linhas adicionadas e removidas (calculadas uma vez, ao criar).
    private(set) var addedLines = 0
    private(set) var removedLines = 0

    /// Limite de cada texto guardado, para a memória não explodir.
    static let maxTextBytes = 200_000

    /// Nome do arquivo (último pedaço do caminho).
    var fileName: String { URL(fileURLWithPath: filePath).lastPathComponent }

    /// `true` se for Markdown (a interface oferece a visão "Formatado").
    var isMarkdown: Bool {
        ["md", "markdown"].contains(URL(fileURLWithPath: filePath).pathExtension.lowercased())
    }

    init(kind: Kind, filePath: String, content: String? = nil, edits: [Edit] = [], isTruncated: Bool = false) {
        self.kind = kind
        self.filePath = filePath
        self.content = content
        self.edits = edits
        self.isTruncated = isTruncated
        // Conta as linhas: no Write tudo é "adicionado"; nas edições, usamos o diff.
        if let content {
            addedLines = LineDiff.lines(of: content).count
        }
        for edit in edits {
            let counts = LineDiff.counts(LineDiff.compute(old: edit.oldText, new: edit.newText))
            addedLines += counts.added
            removedLines += counts.removed
        }
    }

    /// Monta a partir de um evento de ferramenta. Devolve `nil` se não for
    /// Write/Edit/MultiEdit ou se faltar o caminho do arquivo.
    /// Tolerante: campos ausentes ou de tipo errado são ignorados.
    init?(toolName: String?, toolInput: JSONValue?) {
        guard let toolInput, let path = toolInput["file_path"]?.stringValue, !path.isEmpty else { return nil }
        var truncated = false

        // Corta o texto se passar do limite e anota que cortou.
        func limit(_ text: String?) -> String? {
            guard let text else { return nil }
            let (cut, wasCut) = Self.truncate(text)
            if wasCut { truncated = true }
            return cut
        }

        func edit(from value: JSONValue) -> Edit? {
            guard let old = value["old_string"]?.stringValue, let new = value["new_string"]?.stringValue else { return nil }
            var replaceAll = false
            if case .bool(let flag) = value["replace_all"] { replaceAll = flag }
            return Edit(oldText: limit(old) ?? "", newText: limit(new) ?? "", replaceAll: replaceAll)
        }

        switch toolName {
        case "Write":
            guard let content = limit(toolInput["content"]?.stringValue) else { return nil }
            self.init(kind: .write, filePath: path, content: content, isTruncated: truncated)

        case "Edit":
            guard let pair = edit(from: toolInput) else { return nil }
            self.init(kind: .edit, filePath: path, edits: [pair], isTruncated: truncated)

        case "MultiEdit":
            guard case .array(let items)? = toolInput["edits"] else { return nil }
            let pairs = items.compactMap(edit(from:))
            guard !pairs.isEmpty else { return nil }
            self.init(kind: .edit, filePath: path, edits: pairs, isTruncated: truncated)

        default:
            return nil
        }
    }

    /// Corta o texto em `maxBytes` bytes (UTF-8), sem quebrar um caractere no meio.
    static func truncate(_ text: String, maxBytes: Int = maxTextBytes) -> (text: String, wasCut: Bool) {
        guard text.utf8.count > maxBytes else { return (text, false) }
        var cut = String(decoding: text.utf8.prefix(maxBytes), as: UTF8.self)
        // Se cortou no meio de um caractere, o último vira "�": tiramos ele.
        if cut.last == "\u{FFFD}" { cut.removeLast() }
        return (cut, true)
    }
}
