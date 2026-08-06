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
    @State private var streamingText = ""   // respuesta a medio llegar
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
                        if streamingText.isEmpty {
                            HStack(spacing: 6) {
                                ProgressView()
                                Text("Pensando…")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            // La respuesta mientras se escribe: en el reloj es
                            // donde más se agradece no mirar un spinner 15 segundos.
                            WatchBubble(message: ChatMessage(role: .assistant,
                                                             text: streamingText))
                                .id(Self.streamingAnchor)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        if messages.last?.role == .user && !isLoading {
                            Button {
                                Task { await requestAnswer(force: true) }
                            } label: {
                                Label("Reintentar", systemImage: "arrow.clockwise")
                                    .font(.footnote)
                            }
                            .buttonStyle(.glass)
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
                    .buttonStyle(.glass)
                    .disabled(isLoading)
                }
            }
            // Igual que en el iPhone: al abrir un chat existente se ve lo último.
            .defaultScrollAnchor(.bottom)
            .onChange(of: messages.count) {
                if let lastID = messages.last?.id {
                    withAnimation {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: streamingText) {
                // Seguir el texto que va apareciendo, sin animar cada
                // fragmento (serían decenas de animaciones por segundo).
                proxy.scrollTo(Self.streamingAnchor, anchor: .bottom)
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
                // Mismo criterio que en el iPhone, ahora que el reductor es compartido
                jpegs.append(ImageDownsampler.jpeg(from: data) ?? data)
            }
            guard !jpegs.isEmpty else { return }
            let instruction = jpegs.count > 1
                ? "Lee las imágenes (pueden ser partes del mismo ejercicio o varios ejercicios), resuélvelos y explica los pasos."
                : "Lee la imagen, identifica el tipo de ejercicio, resuélvelo y explica los pasos."
            store.append(ChatMessage(role: .user, text: instruction, images: jpegs), to: chatID)
            await requestAnswer(force: true)
        }
    }

    private func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        store.append(ChatMessage(role: .user, text: text), to: chatID)
        await requestAnswer(force: true)
    }

    /// - force: true cuando el usuario lo pide explícitamente (enviar, reintentar).
    ///   Si es false, se cede el turno cuando el iPhone ya está preguntando lo mismo.
    private func requestAnswer(force: Bool = false) async {
        guard store.claimAnswer(for: chatID, force: force) else { return }
        isLoading = true
        errorMessage = nil
        streamingText = ""
        do {
            try await AskService.streamAnswer(
                chatID: chatID, store: store, profile: profile, compact: true) { piece in
                    streamingText += piece
                }
        } catch {
            errorMessage = error.localizedDescription
        }
        streamingText = ""
        store.releaseAnswer(for: chatID)
        isLoading = false
    }

    /// Ancla de scroll de la respuesta en curso (no tiene ID propio como los mensajes).
    private static let streamingAnchor = "streaming-answer"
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
