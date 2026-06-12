//
//  ChatDetailView.swift
//  WatchAI Watch App
//
//  Leer una conversación en el reloj (scrolleable con la corona) y repreguntar.
//

import SwiftUI
import UIKit
import PhotosUI

struct ChatDetailView: View {
    @EnvironmentObject private var store: ChatStore
    let chatID: UUID
    let autoSend: Bool   // true cuando se llega desde AskView con pregunta nueva

    @AppStorage("academicProfile") private var profile = SystemPrompt.defaultProfile
    @State private var draft = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var photoItems: [PhotosPickerItem] = []

    private var messages: [ChatMessage] {
        store.chat(with: chatID)?.messages ?? []
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(messages) { message in
                        WatchBubble(message: message)
                            .id(message.id)
                    }

                    if isLoading {
                        HStack(spacing: 6) {
                            ProgressView()
                            Text("Pensando…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        if messages.last?.role == .user && !isLoading {
                            Button {
                                Task { await requestAnswer() }
                            } label: {
                                Label("Reintentar", systemImage: "arrow.clockwise")
                                    .font(.footnote)
                            }
                        }
                    }

                    TextField("Repreguntar…", text: $draft)
                        .onSubmit {
                            Task { await sendDraft() }
                        }
                        .disabled(isLoading)
                        .padding(.top, 4)

                    // Agregar fotos al chat (se mandan directo a resolver)
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 4, matching: .images) {
                        Label("Agregar fotos", systemImage: "photo")
                            .font(.footnote)
                    }
                    .disabled(isLoading)
                }
            }
            .onChange(of: messages.count) {
                if let lastID = messages.last?.id {
                    withAnimation {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
        .task {
            // Pregunta pendiente de respuesta → se pide al abrir el chat
            if messages.last?.role == .user && !isLoading {
                await requestAnswer()
            }
        }
        .onChange(of: photoItems) {
            handlePhotos()
        }
    }

    private func handlePhotos() {
        let items = photoItems
        guard !items.isEmpty else { return }
        photoItems = []
        Task {
            var jpegs: [Data] = []
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                // Solo recomprimir si pesa mucho (ver ContentView)
                if data.count > 300_000 {
                    jpegs.append(UIImage(data: data)?.jpegData(compressionQuality: 0.7) ?? data)
                } else {
                    jpegs.append(data)
                }
            }
            guard !jpegs.isEmpty else { return }
            let instruction = jpegs.count > 1
                ? "Lee las imágenes (pueden ser partes del mismo ejercicio o varios ejercicios), resuélvelos y explica los pasos."
                : "Lee la imagen, identifica el tipo de ejercicio, resuélvelo y explica los pasos."
            store.append(ChatMessage(role: .user, text: instruction, images: jpegs), to: chatID)
            await requestAnswer()
        }
    }

    private func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        store.append(ChatMessage(role: .user, text: text), to: chatID)
        await requestAnswer()
    }

    private func requestAnswer() async {
        isLoading = true
        errorMessage = nil
        do {
            try await AskService.requestAnswer(
                chatID: chatID, store: store, profile: profile, compact: true)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// Burbuja compacta para el reloj: pregunta en gris, respuesta con
// ecuaciones centradas en serif (igual que el iPhone, en miniatura).
struct WatchBubble: View {
    let message: ChatMessage

    private func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options))
            ?? AttributedString(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(message.images.enumerated()), id: \.offset) { _, data in
                if let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            if !message.text.isEmpty {
                if message.role == .user {
                    Text(message.text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(message.text.answerLines) { line in
                        if line.isEquation {
                            Text(line.text)
                                .font(.system(.body, design: .serif))
                                .frame(maxWidth: .infinity, alignment: .center)
                        } else {
                            Text(markdown(line.text))
                                .font(.footnote)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}
