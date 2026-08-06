//
//  AskService.swift
//  WatchAI
//
//  El camino único para pedirle una respuesta a la IA, usado por el iPhone
//  y por el Watch: arma el system prompt, llama al cliente y guarda la respuesta.
//

import Foundation

@MainActor
enum AskService {
    /// Pide la respuesta para el último mensaje del chat y la agrega al store,
    /// avisando por `onDelta` cada vez que llega un pedazo nuevo.
    /// El mensaje se guarda UNA sola vez, al final: ir escribiéndolo a disco
    /// en cada fragmento castigaría el almacenamiento sin ningún beneficio.
    /// - compact: true en el Watch (respuestas más cortas para pantalla chica).
    static func streamAnswer(chatID: UUID, store: ChatStore,
                             profile: String, compact: Bool,
                             onDelta: (String) -> Void) async throws {
        guard let chat = store.chat(with: chatID) else { return }
        let client = GeminiClient(apiKey: KeychainStore.read(KeychainStore.geminiKeyName) ?? "")
        let system = SystemPrompt.build(profile: profile, compact: compact)

        var full = ""
        for try await piece in client.stream(messages: chat.messages, system: system) {
            full += piece
            onDelta(piece)
        }

        guard !full.isEmpty else { throw LLMError.emptyResponse }
        store.append(ChatMessage(role: .assistant, text: full), to: chatID)
    }

    /// Igual que el anterior, para quien no necesite ver el progreso.
    static func requestAnswer(chatID: UUID, store: ChatStore,
                              profile: String, compact: Bool) async throws {
        try await streamAnswer(chatID: chatID, store: store,
                               profile: profile, compact: compact) { _ in }
    }
}
