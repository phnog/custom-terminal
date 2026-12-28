import Foundation

/// Um evento de hook como o app o recebeu: o evento em si + quando chegou
/// + o PID do processo `claude` que o disparou (vem no cabeçalho `X-Claude-PID`).
nonisolated struct ReceivedEvent: Sendable, Identifiable {
    let id = UUID()
    let receivedAt: Date
    let pid: Int32?
    let event: HookEvent
}
