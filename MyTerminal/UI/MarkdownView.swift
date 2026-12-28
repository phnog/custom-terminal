import SwiftUI

/// Um pedaço de um texto Markdown: título, parágrafo, item de lista…
nonisolated enum MarkdownBlock: Sendable, Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    /// `marker`: "•", "1.", "☐" ou "☑"; `indent`: nível de recuo (0, 1, 2…).
    case listItem(marker: String, text: String, indent: Int)
    case quote(String)
    case code(language: String?, text: String)
    /// Tabelas: mostradas como texto monoespaçado (alinhadas como no arquivo).
    case table(String)
    case rule
}

/// Divide o Markdown em blocos, linha a linha.
///
/// O `AttributedString(markdown:)` entende a sintaxe toda, mas o `Text` do SwiftUI
/// só desenha a parte "dentro da linha" (negrito, itálico, `código`, links).
/// Por isso os blocos (títulos, listas, código…) são separados aqui, e cada
/// pedaço de texto é formatado depois com o `AttributedString`.
nonisolated enum MarkdownParser {

    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var table: [String] = []
        var code: [String]? = nil        // não-nil = estamos dentro de um bloco ```
        var codeLanguage: String?

        // Fecha o que estiver aberto (parágrafo, citação, tabela).
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
            if !table.isEmpty { blocks.append(.table(table.joined(separator: "\n"))); table = [] }
        }

        for rawLine in LineDiff.lines(of: text) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            // Dentro de um bloco de código: tudo é código até o ``` de fechamento.
            if code != nil {
                if line.hasPrefix("```") || line.hasPrefix("~~~") {
                    blocks.append(.code(language: codeLanguage, text: code!.joined(separator: "\n")))
                    code = nil
                } else {
                    code!.append(rawLine)
                }
                continue
            }

            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flush()
                let language = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                codeLanguage = language.isEmpty ? nil : language
                code = []
                continue
            }

            if line.isEmpty { flush(); continue }

            // Linha horizontal: ---, ***, ___
            if line.count >= 3, let first = line.first, "-*_".contains(first),
               line.allSatisfy({ $0 == first || $0 == " " }) {
                flush(); blocks.append(.rule); continue
            }

            // Título: # até ######
            if line.hasPrefix("#") {
                let level = line.prefix { $0 == "#" }.count
                let rest = line.dropFirst(level)
                if level <= 6, rest.isEmpty || rest.hasPrefix(" ") {
                    flush()
                    blocks.append(.heading(level: level, text: rest.trimmingCharacters(in: .whitespaces)))
                    continue
                }
            }

            // Citação: > texto
            if line.hasPrefix(">") {
                if !paragraph.isEmpty || !table.isEmpty { flush() }
                quote.append(line.dropFirst().trimmingCharacters(in: .whitespaces))
                continue
            }

            // Tabela: linhas que começam com |
            if line.hasPrefix("|") {
                if !paragraph.isEmpty || !quote.isEmpty { flush() }
                table.append(line)
                continue
            }

            // Item de lista: "- ", "* ", "+ ", "1. ", "1) ", com caixinha opcional "[ ]" / "[x]".
            if let item = listItem(rawLine) {
                flush()
                blocks.append(item)
                continue
            }

            if !quote.isEmpty || !table.isEmpty { flush() }
            paragraph.append(line)
        }

        // Arquivo terminou com um ``` aberto: mostra o código mesmo assim.
        if let code { blocks.append(.code(language: codeLanguage, text: code.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    private static func listItem(_ rawLine: String) -> MarkdownBlock? {
        // Recuo: cada 2 espaços (ou um tab) = um nível.
        let leading = rawLine.prefix { $0 == " " || $0 == "\t" }
        let indent = leading.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
        let line = rawLine.dropFirst(leading.count)

        var marker: String
        var rest: Substring
        if let first = line.first, "-*+".contains(first), line.dropFirst().first == " " {
            marker = "•"
            rest = line.dropFirst(2)
        } else {
            let digits = line.prefix { $0.isNumber }
            let after = line.dropFirst(digits.count)
            guard !digits.isEmpty, digits.count <= 9, let sep = after.first, sep == "." || sep == ")",
                  after.dropFirst().first == " " else { return nil }
            marker = "\(digits)."
            rest = after.dropFirst(2)
        }
        // Caixinha de tarefa.
        if rest.hasPrefix("[ ] ") { marker = "☐"; rest = rest.dropFirst(4) }
        else if rest.hasPrefix("[x] ") || rest.hasPrefix("[X] ") { marker = "☑"; rest = rest.dropFirst(4) }
        return .listItem(marker: marker, text: rest.trimmingCharacters(in: .whitespaces), indent: indent)
    }

    /// Formata negrito, itálico, `código` e links de um pedaço de texto,
    /// mantendo as quebras de linha. Se não der, devolve o texto puro.
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Desenha o Markdown já dividido em blocos.
struct MarkdownView: View {
    let text: String

    var body: some View {
        let blocks = MarkdownParser.parse(text)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(blocks.indices, id: \.self) { i in
                    BlockView(block: blocks[i])
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 820, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct BlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(MarkdownParser.inline(text))
                .font(Self.headingFont(level))
                .padding(.top, level <= 2 ? 8 : 4)
            if level <= 2 { Divider() }

        case .paragraph(let text):
            Text(MarkdownParser.inline(text))
                .fixedSize(horizontal: false, vertical: true)

        case .listItem(let marker, let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).foregroundStyle(.secondary).frame(minWidth: 14, alignment: .trailing)
                Text(MarkdownParser.inline(text)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 18)

        case .quote(let text):
            Text(MarkdownParser.inline(text))
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 3) }

        case .code(_, let text), .table(let text):
            ScrollView(.horizontal) {
                Text(text.isEmpty ? " " : text)
                    .font(.callout.monospaced())
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))

        case .rule:
            Divider()
        }
    }

    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .title.bold()
        case 2: .title2.bold()
        case 3: .title3.bold()
        default: .headline
        }
    }
}
