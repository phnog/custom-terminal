import Foundation

/// Uma linha do diff: igual, adicionada (+) ou removida (−).
nonisolated struct DiffLine: Identifiable, Sendable, Equatable {
    enum Kind: Sendable, Equatable { case same, added, removed }

    /// Posição na lista (serve de id para o `ForEach`).
    let id: Int
    let kind: Kind
    let text: String
    /// Número da linha no texto antigo (nil se a linha foi adicionada).
    let oldNumber: Int?
    /// Número da linha no texto novo (nil se a linha foi removida).
    let newNumber: Int?
}

/// Diff por linhas entre dois textos.
///
/// Função pura (sem tela), para poder testar. Usa o `CollectionDifference`
/// da biblioteca padrão do Swift (`novas.difference(from: antigas)`).
nonisolated enum LineDiff {

    /// Acima disso (linhas diferentes dos dois lados) não calculamos o diff fino:
    /// mostramos tudo como removido + adicionado, para não travar a tela.
    static let maxMiddleLines = 4_000

    /// Quebra o texto em linhas. Um "\n" no fim não cria uma linha vazia extra.
    static func lines(of text: String) -> [String] {
        if text.isEmpty { return [] }
        // `isNewline` também pega "\r\n" (que no Swift é um caractere só).
        var result = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if result.last == "" { result.removeLast() }
        return result
    }

    static func compute(old: String, new: String) -> [DiffLine] {
        compute(oldLines: lines(of: old), newLines: lines(of: new))
    }

    static func compute(oldLines: [String], newLines: [String]) -> [DiffLine] {
        // 1. Começo e fim iguais saem do cálculo (deixa tudo bem mais rápido).
        var prefix = 0
        while prefix < oldLines.count, prefix < newLines.count, oldLines[prefix] == newLines[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < oldLines.count - prefix, suffix < newLines.count - prefix,
              oldLines[oldLines.count - 1 - suffix] == newLines[newLines.count - 1 - suffix] { suffix += 1 }

        let oldMiddle = Array(oldLines[prefix ..< oldLines.count - suffix])
        let newMiddle = Array(newLines[prefix ..< newLines.count - suffix])

        // 2. Quais linhas do meio saíram (posições no antigo) e quais entraram (no novo).
        var removed = Set<Int>()
        var inserted = Set<Int>()
        if oldMiddle.count > maxMiddleLines && newMiddle.count > maxMiddleLines {
            removed = Set(oldMiddle.indices)
            inserted = Set(newMiddle.indices)
        } else {
            for change in newMiddle.difference(from: oldMiddle) {
                switch change {
                case .remove(let offset, _, _): removed.insert(offset)
                case .insert(let offset, _, _): inserted.insert(offset)
                }
            }
        }

        // 3. Anda pelos dois textos ao mesmo tempo montando as linhas.
        var result: [DiffLine] = []
        result.reserveCapacity(oldLines.count + inserted.count)
        func add(_ kind: DiffLine.Kind, _ text: String, _ oldNumber: Int?, _ newNumber: Int?) {
            result.append(DiffLine(id: result.count, kind: kind, text: text, oldNumber: oldNumber, newNumber: newNumber))
        }

        for i in 0 ..< prefix { add(.same, oldLines[i], i + 1, i + 1) }

        var i = 0, j = 0   // posições no meio do antigo (i) e do novo (j)
        while i < oldMiddle.count || j < newMiddle.count {
            if i < oldMiddle.count, removed.contains(i) {
                add(.removed, oldMiddle[i], prefix + i + 1, nil)
                i += 1
            } else if j < newMiddle.count, inserted.contains(j) {
                add(.added, newMiddle[j], nil, prefix + j + 1)
                j += 1
            } else if i < oldMiddle.count, j < newMiddle.count {
                add(.same, oldMiddle[i], prefix + i + 1, prefix + j + 1)
                i += 1; j += 1
            } else {
                break   // não deveria acontecer; evita laço infinito
            }
        }

        for k in 0 ..< suffix {
            let oi = oldLines.count - suffix + k, ni = newLines.count - suffix + k
            add(.same, oldLines[oi], oi + 1, ni + 1)
        }
        return result
    }

    /// Quantas linhas entraram (+N) e saíram (−M).
    static func counts(_ lines: [DiffLine]) -> (added: Int, removed: Int) {
        var added = 0, removed = 0
        for line in lines {
            if line.kind == .added { added += 1 } else if line.kind == .removed { removed += 1 }
        }
        return (added, removed)
    }
}
