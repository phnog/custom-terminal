import SwiftUI

/// A janela principal, em três colunas (opção A):
///
///     ┌ Projetos ──┬ Agente selecionado ─┬ Diagrama da sessão ─────────────┐
///     │ ● my_term  │ ● Explore #2        │        ┌──────────┐             │
///     │ ⚠ api-bot  │ AGORA               │        │Principal │             │
///     │            │ 📄 Lendo Agent...   │        └────┬─────┘             │
///     │            │ ANTES               │      ┌──────┴──────┐            │
///     │            │ 🔎 Buscou "apply"   │   ┌──┴───┐     ┌───┴──┐         │
///     └────────────┴─────────────────────┴───┴──────┴─────┴──────┴─────────┘
///
/// `NavigationSplitView` é o componente do SwiftUI para esse layout em colunas.
struct MainView: View {
    let model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } content: {
            AgentPanelView(model: model)
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
        } detail: {
            SessionView(model: model)
        }
        .frame(minWidth: 1150, minHeight: 640)
    }
}

#Preview {
    MainView(model: AppModel())
}
