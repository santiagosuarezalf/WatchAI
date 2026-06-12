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
    /// Pide la respuesta para el último mensaje del chat y la agrega al store.
    /// - compact: true en el Watch (respuestas más cortas para pantalla chica).
    static func requestAnswer(chatID: UUID, store: ChatStore,
                              profile: String, compact: Bool) async throws {
        guard let chat = store.chat(with: chatID) else { return }
        let client = GeminiClient(apiKey: KeychainStore.read(KeychainStore.geminiKeyName) ?? "")
        let answer = try await client.ask(
            messages: chat.messages,
            system: SystemPrompt.build(profile: profile, compact: compact))
        store.append(ChatMessage(role: .assistant, text: answer), to: chatID)
    }
}
