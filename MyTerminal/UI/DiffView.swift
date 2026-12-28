import SwiftUI

/// Mostra o diff de uma edição: linhas removidas em vermelho (−), adicionadas
/// em verde (+) e iguais sem cor. No MultiEdit, um bloco por par.
///
/// Os números de linha são do trecho trocado (o hook não manda o arquivo todo).
struct DiffView: View {
    let blocks: [[DiffLine]]
    let edits: [FileChange.Edit]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(blocks.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 6) {
                        if blocks.count > 1 || edits[safe: index]?.replaceAll == true {
                            blockTitle(index)
                        }
                        DiffBlock(lines: blocks[index])
                    }
                }
            }
            .padding(12)
        }
    }

    private func blockTitle(_ index: Int) -> some View {
        let counts = LineDiff.counts(blocks[index])
        return HStack(spacing: 8) {
            if blocks.count > 1 { Text("Trecho \(index + 1) de \(blocks.count)").font(.caption.weight(.semibold)) }
            LineCounts(added: counts.added, removed: counts.removed)
            if edits[safe: index]?.replaceAll == true {
                Text("troca todas as ocorrências").font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// Um bloco de diff, com borda.
private struct DiffBlock: View {
    let lines: [DiffLine]

    var body: some View {
        // Largura da coluna de números conforme o maior número.
        let biggest = lines.map { max($0.oldNumber ?? 0, $0.newNumber ?? 0) }.max() ?? 1
        let gutter = CGFloat(String(biggest).count) * 8 + 6

        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                HStack(alignment: .top, spacing: 6) {
                    Text(line.oldNumber.map(String.init) ?? "").frame(width: gutter, alignment: .trailing)
                    Text(line.newNumber.map(String.init) ?? "").frame(width: gutter, alignment: .trailing)
                    Text(Self.prefix(line.kind)).foregroundStyle(Self.color(line.kind)).frame(width: 10)
                    Text(line.text.isEmpty ? " " : line.text)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(.tertiary)
                .font(.callout.monospaced())
                .padding(.vertical, 1)
                .padding(.horizontal, 6)
                .background(Self.background(line.kind))
            }
            if lines.isEmpty {
                Text("(trecho vazio)").font(.callout).foregroundStyle(.secondary).padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
    }

    static func prefix(_ kind: DiffLine.Kind) -> String {
        switch kind {
        case .same: " "
        case .added: "+"
        case .removed: "-"
        }
    }

    static func color(_ kind: DiffLine.Kind) -> Color {
        switch kind {
        case .same: .secondary
        case .added: .green
        case .removed: .red
        }
    }

    static func background(_ kind: DiffLine.Kind) -> Color {
        switch kind {
        case .same: .clear
        case .added: .green.opacity(0.14)
        case .removed: .red.opacity(0.14)
        }
    }
}

nonisolated extension Array {
    /// `lista[safe: 3]`: devolve nil em vez de travar se o índice não existir.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
