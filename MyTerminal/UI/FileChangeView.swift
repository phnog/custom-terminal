import AppKit
import SwiftUI

/// O que abre a sheet: a mudança de arquivo + quem fez e quando.
///
/// O diff é calculado aqui, uma vez só (quando você clica), e não a cada
/// redesenho da tela.
struct FileSheetItem: Identifiable {
    let id = UUID()
    let change: FileChange
    let agentName: String
    let time: Date
    /// Para `Edit`/`MultiEdit`: um diff por par (antigo → novo).
    let diffBlocks: [[DiffLine]]

    init(activity: Activity, change: FileChange, agentName: String) {
        self.change = change
        self.agentName = agentName
        self.time = activity.time
        self.diffBlocks = change.kind == .edit
            ? change.edits.map { LineDiff.compute(old: $0.oldText, new: $0.newText) }
            : []
    }
}

/// A sheet "ver arquivo" / "ver mudanças".
struct FileChangeSheet: View {
    let item: FileSheetItem
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case formatted = "Formatado", text = "Texto"
        var id: Self { self }
    }
    @State private var mode: Mode = .formatted

    private var change: FileChange { item.change }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(minWidth: 760, idealWidth: 900, minHeight: 520, idealHeight: 680)
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: change.kind == .write ? "doc.badge.plus" : "pencil")
                    .foregroundStyle(.secondary)
                Text(change.fileName).font(.title3.bold()).lineLimit(1)
                LineCounts(added: change.addedLines, removed: change.kind == .edit ? change.removedLines : nil)
                Spacer()
                if change.kind == .write && change.isMarkdown {
                    Picker("Visão", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            Text(Format.abbreviatedPath(change.filePath))
                .font(.caption.monospaced()).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
                .textSelection(.enabled)
                .help(change.filePath)
            HStack(spacing: 10) {
                Text("\(change.kind == .write ? "Escrito" : "Editado") por \(item.agentName) às \(item.time.formatted(date: .omitted, time: .standard))")
                    .lineLimit(1)
                if change.isTruncated {
                    Label("conteúdo cortado (passou de \(FileChange.maxTextBytes / 1000) KB)",
                          systemImage: "scissors")
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Copiar", systemImage: "doc.on.doc") { copy() }
                    .help(change.kind == .write ? "Copiar o conteúdo" : "Copiar o diff")
                Button("Mostrar no Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: change.filePath)])
                }
                .disabled(!FileManager.default.fileExists(atPath: change.filePath))
                Button("Fechar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .padding(14)
    }

    // MARK: Conteúdo

    @ViewBuilder private var content: some View {
        switch change.kind {
        case .write:
            let text = change.content ?? ""
            if change.isMarkdown && mode == .formatted {
                MarkdownView(text: text)
            } else {
                CodeTextView(text: text)
            }
        case .edit:
            DiffView(blocks: item.diffBlocks, edits: change.edits)
        }
    }

    /// Copia para a área de transferência: o conteúdo (Write) ou o diff em texto (Edit).
    private func copy() {
        let text: String
        if change.kind == .write {
            text = change.content ?? ""
        } else {
            text = item.diffBlocks.map { block in
                block.map { line in
                    switch line.kind {
                    case .same: "  " + line.text
                    case .added: "+ " + line.text
                    case .removed: "- " + line.text
                    }
                }.joined(separator: "\n")
            }.joined(separator: "\n\n")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// "+12 −3" em verde e vermelho. `removed: nil` mostra só o "+".
struct LineCounts: View {
    let added: Int
    let removed: Int?

    var body: some View {
        HStack(spacing: 4) {
            Text("+\(added)").foregroundStyle(.green)
            if let removed { Text("−\(removed)").foregroundStyle(.red) }
        }
        .font(.caption.monospacedDigit().weight(.medium))
    }
}

/// Texto monoespaçado com números de linha. `LazyVStack`: só desenha o que aparece.
struct CodeTextView: View {
    let text: String

    var body: some View {
        let lines = LineDiff.lines(of: text)
        let gutter = CGFloat(String(max(lines.count, 1)).count) * 8 + 10

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lines.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(i + 1)")
                            .foregroundStyle(.tertiary)
                            .frame(width: gutter, alignment: .trailing)
                        Text(lines[i].isEmpty ? " " : lines[i])   // linha vazia ainda ocupa altura
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.callout.monospaced())
                    .padding(.vertical, 1)
                }
            }
            .padding(12)
        }
        .overlay {
            if lines.isEmpty { ContentUnavailableView("Arquivo vazio", systemImage: "doc") }
        }
    }
}
