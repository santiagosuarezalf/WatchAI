//
//  AskView.swift
//  WatchAI Watch App
//
//  Hacer una pregunta desde el reloj. El TextField de watchOS trae gratis
//  los tres modos de entrada: dictado 🎤, garabato ✍️ y teclado QWERTY.
//

import SwiftUI

struct AskView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var question = ""
    @State private var newChatID: UUID?

    var body: some View {
        VStack(spacing: 12) {
            TextField("Preguntá algo…", text: $question)
            Button {
                send()
            } label: {
                Label("Preguntar", systemImage: "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 4)
        .navigationTitle("Preguntar")
        .navigationDestination(item: $newChatID) { id in
            ChatDetailView(chatID: id, autoSend: true)
        }
    }

    private func send() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var chat = Chat(title: String(text.prefix(40)))
        chat.messages.append(ChatMessage(role: .user, text: text))
        store.add(chat)
        question = ""
        newChatID = chat.id
    }
}

#Preview {
    NavigationStack {
        AskView()
            .environmentObject(ChatStore())
    }
}
