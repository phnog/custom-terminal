#if DEBUG
import AppKit
import SwiftUI

/// Modo de captura de telas (só em DEBUG), usado para gerar os prints do README.
///
/// Ativado pelo argumento `-screenshots <pastaDeSaída>`:
///
///     MyTerminal.app/Contents/MacOS/MyTerminal -screenshots /tmp/prints
///
/// Nesse modo o app NÃO liga o servidor (não disputa a porta 47820 com o app
/// "de verdade"), monta cada cena aplicando os eventos das gravações em
/// `Resources/Samples`, salva um PNG da própria janela e encerra.
///
/// A captura usa `cacheDisplay(in:to:)`: a view desenha a si mesma num bitmap.
/// Não precisa de permissão de gravação de tela.
enum ScreenshotMode {

    /// A pasta passada em `-screenshots`, ou `nil` se o modo não foi pedido.
    static var outputDirectory: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screenshots"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    static let windowSize = CGSize(width: 1440, height: 880)

    /// Uma linha gravada pelo logger: o horário e o evento.
    private struct LoggedLine: Decodable {
        let ts: String
        let ppid: Int32?
        let event: HookEvent
    }

    // MARK: Roteiro

    static func run(model: AppModel, to directory: URL) async {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let window = try await mainWindow()
            window.setContentSize(windowSize)
            window.center()
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .seconds(1))
            makeSidebarWindow(model: model, matching: window)

            // 1. Visão geral: dois subagentes rodando, um deles selecionado.
            let sub = try load("subagentes")
            let secondStart = sub.indices.filter { sub[$0].event.kind == .subagentStart }.dropFirst().first ?? 0
            let liveTool = sub.indices.first { $0 > secondStart && sub[$0].event.kind == .preToolUse } ?? secondStart
            apply(sub, through: liveTool, model: model)
            if let agentId = sub[liveTool].event.agentId { selectSubagent(agentId, model: model) }
            try await shoot(window, "visao-geral", in: directory)

            // 2. Painel do agente: a sessão com arquivos, subagente que escreveu o README.
            let files = try load("arquivos")
            apply(files, through: files.count - 1, model: model)
            let writer = model.graph.agents.values.first { node in
                node.activities.contains { $0.fileChange?.kind == .write }
            }
            if let writer { model.selectAgent(writer) }
            try await shoot(window, "painel-agente", in: directory)

            // 3. Sheet "ver arquivo" do README, no modo Formatado.
            if let writer, let activity = writer.activities.last(where: { $0.fileChange?.kind == .write }),
               let change = activity.fileChange {
                model.presentedFile = FileSheetItem(activity: activity, change: change, agentName: writer.displayName)
                try await shootSheet(of: window, "ver-arquivo", in: directory)
                model.presentedFile = nil
                try await Task.sleep(for: .seconds(1))
            }

            // 4. Sheet "ver mudanças" da maior edição de código.
            let editor = model.graph.agents.values.first { node in
                node.activities.contains { $0.fileChange?.kind == .edit }
            }
            if let editor {
                model.selectAgent(editor)
                let edit = editor.activities
                    .filter { $0.fileChange?.kind == .edit }
                    .max { ($0.fileChange?.addedLines ?? 0) < ($1.fileChange?.addedLines ?? 0) }
                if let edit, let change = edit.fileChange {
                    try await Task.sleep(for: .seconds(1))
                    model.presentedFile = FileSheetItem(activity: edit, change: change, agentName: editor.displayName)
                    try await shootSheet(of: window, "diff", in: directory)
                    model.presentedFile = nil
                    try await Task.sleep(for: .seconds(1))
                }
            }

            // 5. Esperando você: logo depois do primeiro pedido de permissão.
            let perm = try load("permissoes")
            let firstRequest = perm.firstIndex { $0.event.kind == .permissionRequest } ?? perm.count - 1
            apply(perm, through: firstRequest, model: model)
            try await shoot(window, "aguarda-voce", in: directory)

            print("ScreenshotMode: prints salvos em \(directory.path)")
        } catch {
            FileHandle.standardError.write(Data("ScreenshotMode falhou: \(error)\n".utf8))
        }
        NSApp.terminate(nil)
    }

    // MARK: Cenas

    /// Lê uma gravação mantendo os horários originais.
    private static func load(_ name: String) throws -> [ReceivedEvent] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jsonl")
                ?? Bundle.main.url(forResource: name, withExtension: "jsonl", subdirectory: "Samples") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).jsonl"])
        }
        let parser = ISO8601DateFormatter()
        let text = try String(contentsOf: url, encoding: .utf8)
        return try text.split(separator: "\n").map { line in
            let logged = try JSONDecoder().decode(LoggedLine.self, from: Data(line.utf8))
            return ReceivedEvent(receivedAt: parser.date(from: logged.ts) ?? Date(), pid: logged.ppid, event: logged.event)
        }
    }

    /// Limpa tudo e aplica os eventos até `last` (inclusive), de uma vez.
    /// Os horários são deslocados para que o último evento tenha sido "agora há pouco",
    /// assim durações e "há 3s" ficam com cara de ao vivo.
    private static func apply(_ events: [ReceivedEvent], through last: Int, model: AppModel) {
        model.clear()
        guard events.indices.contains(last) else { return }
        let shift = Date().addingTimeInterval(-4).timeIntervalSince(events[last].receivedAt)
        for e in events[...last] {
            model.receive(ReceivedEvent(receivedAt: e.receivedAt.addingTimeInterval(shift), pid: e.pid, event: e.event))
        }
    }

    private static func selectSubagent(_ agentId: String, model: AppModel) {
        if let node = model.graph.agents.values.first(where: { $0.agentId == agentId }) {
            model.selectAgent(node)
        }
    }

    // MARK: Captura

    /// Uma cópia da sidebar numa janela comum, fora da tela.
    ///
    /// No macOS 26 a sidebar de verdade fica dentro de um "vidro" (Liquid Glass)
    /// com efeitos que o `cacheDisplay` não sabe desenhar (sai um retângulo branco).
    /// A cópia usa a mesma `SidebarView` e o mesmo `AppModel`, então mostra
    /// exatamente os mesmos dados; na captura ela é desenhada no lugar do vidro.
    private static var sidebarWindow: NSWindow?

    private static func makeSidebarWindow(model: AppModel, matching window: NSWindow) {
        guard let root = window.contentView?.superview,
              let glass = descendants(of: root).first(where: { String(describing: type(of: $0)).contains("GlassEffectView") })
        else { return }
        let copy = NSWindow(contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: glass.bounds.size),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        copy.isReleasedWhenClosed = false
        copy.appearance = window.effectiveAppearance
        copy.backgroundColor = NSColor(white: 0.16, alpha: 1)
        // Espaço no topo: na janela de verdade a barra de título fica por cima da sidebar.
        copy.contentView = NSHostingView(rootView: SidebarView(model: model).safeAreaPadding(.top, 44))
        copy.orderBack(nil)
        sidebarWindow = copy
    }

    /// Espera a janela principal do SwiftUI aparecer.
    private static func mainWindow() async throws -> NSWindow {
        for _ in 0..<50 {
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }) {
                return window
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "a janela não apareceu"])
    }

    /// Espera o SwiftUI desenhar e salva a janela inteira (com a barra de título).
    private static func shoot(_ window: NSWindow, _ name: String, in directory: URL) async throws {
        try await Task.sleep(for: .seconds(1.5))
        try save(window, to: directory.appending(path: "\(name).png"))
    }

    /// A sheet é outra janela, presa à principal: espera ela abrir e salva só ela.
    private static func shootSheet(of window: NSWindow, _ name: String, in directory: URL) async throws {
        for _ in 0..<30 where window.attachedSheet == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let sheet = window.attachedSheet else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "a sheet \(name) não abriu"])
        }
        try await Task.sleep(for: .seconds(1.5))
        try save(sheet, to: directory.appending(path: "\(name).png"))
    }

    private static func save(_ window: NSWindow, to url: URL) throws {
        // O "superview" do contentView é a moldura da janela (inclui a barra de título).
        guard let root = window.contentView?.superview ?? window.contentView else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "janela sem view"])
        }
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        let rep = try snapshot(root)

        // No macOS 26 a sidebar fica dentro de um "vidro" (Liquid Glass) que o
        // `cacheDisplay` não sabe desenhar: sai um retângulo branco. Por cima dele
        // desenhamos um fundo escuro arredondado e a cópia da sidebar (`sidebarWindow`).
        let glasses = descendants(of: root).filter { String(describing: type(of: $0)).contains("GlassEffectView") }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        for glass in glasses {
            let frame = glass.convert(glass.bounds, to: root)
            NSColor(white: 0.16, alpha: 1).setFill()
            NSBezierPath(roundedRect: frame, xRadius: 18, yRadius: 18).fill()
            if let sidebar = sidebarWindow, let content = sidebar.contentView {
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: frame, xRadius: 18, yRadius: 18).addClip()
                try snapshot(content).draw(in: frame)
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        // Os botões fechar/minimizar/zoom também não saem no `cacheDisplay`:
        // desenhamos as três bolinhas nas cores padrão do macOS.
        let widgetColors: [String: NSColor] = [
            "_NSThemeCloseWidget": NSColor(srgbRed: 1.00, green: 0.37, blue: 0.34, alpha: 1),
            "_NSThemeWidget": NSColor(srgbRed: 1.00, green: 0.74, blue: 0.18, alpha: 1),
            "_NSThemeZoomWidget": NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1),
        ]
        for widget in descendants(of: root) {
            guard let color = widgetColors[String(describing: type(of: widget))] else { continue }
            let frame = widget.convert(widget.bounds, to: root)
            NSColor(white: 0.16, alpha: 1).setFill()
            frame.insetBy(dx: -2, dy: -2).fill()
            color.setFill()
            NSBezierPath(ovalIn: frame.insetBy(dx: 1, dy: 1)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }

    /// A view desenhada num bitmap (na resolução da tela).
    private static func snapshot(_ view: NSView) throws -> NSBitmapImageRep {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        // Desenha com a aparência da janela (escura ou clara), não a padrão.
        (view.window?.effectiveAppearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        return rep
    }

    /// A view e todas as que estão dentro dela.
    private static func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }
}
#endif
