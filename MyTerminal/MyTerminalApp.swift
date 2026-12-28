import SwiftUI

/// Ponto de entrada do app. O `@main` diz ao Swift que a execução começa aqui.
@main
struct MyTerminalApp: App {
    /// Liga o "delegate" abaixo ao app SwiftUI (comportamentos do macOS).
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// O estado do app. `@State` faz o SwiftUI criar uma única vez e manter vivo.
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainView(model: model)
                // `.task` roda quando a janela aparece: liga o servidor.
                .task {
                    guard !AppModel.isRunningTests else { return }
                    #if DEBUG
                    // `-screenshots <pasta>`: gera os prints do README (sem ligar o servidor).
                    if let directory = ScreenshotMode.outputDirectory {
                        await ScreenshotMode.run(model: model, to: directory)
                        return
                    }
                    #endif
                    await model.start()
                }
        }
        // Menu "Demonstração" na barra de menus do macOS.
        .commands {
            CommandMenu("Demonstração") {
                Button("Reproduzir sessões de exemplo") {
                    Task { await model.playDemo() }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model.isPlayingDemo)

                Button("Limpar tudo") { model.clear() }
                    .keyboardShortcut(.delete, modifiers: [.command, .shift])
            }
        }
    }
}

/// Ajustes de comportamento do app no macOS.
///
/// Um "delegate" é um objeto que o sistema consulta em momentos-chave
/// ("posso encerrar?", "a última janela fechou, e agora?").
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// No macOS, fechar a janela normalmente NÃO encerra o app: ele continuaria
    /// rodando escondido, com o servidor ligado e a porta ocupada.
    /// Enquanto não temos o ícone na menu bar (Fase 2), fechar a janela encerra tudo.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
