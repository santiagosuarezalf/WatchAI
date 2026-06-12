//
//  ChatView.swift
//  WatchAI
//
//  Una conversación: burbujas de mensajes (texto y/o foto) + campo para repreguntar.
//

import SwiftUI
import PhotosUI

struct ChatView: View {
    @EnvironmentObject private var store: ChatStore
    let chatID: UUID
    let autoSend: Bool   // true cuando se llega desde el flujo de cámara

    @AppStorage("academicProfile") private var profile = SystemPrompt.defaultProfile
    @State private var draft = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var pendingImages: [Data] = []   // fotos adjuntas sin enviar (JPEG listos)
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showCamera = false

    private var messages: [ChatMessage] {
        store.chat(with: chatID)?.messages ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(messages) { message in
                            MessageBubble(message: message)
                                .id(message.id)
                        }
                        if isLoading {
                            HStack {
                                ProgressView()
                                Text("Pensando…")
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding(.vertical)
                }
                .onChange(of: messages.count) {
                    if let lastID = messages.last?.id {
                        withAnimation {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            if let errorMessage {
                VStack(spacing: 6) {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                    // La pregunta ya está en el chat, solo falta la respuesta
                    if messages.last?.role == .user && !isLoading {
                        Button {
                            Task { await requestAnswer() }
                        } label: {
                            Label("Reintentar", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal)
            }

            pendingImagesBar
            inputBar
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                if let jpeg = ImageDownsampler.jpeg(from: image) {
                    pendingImages.append(jpeg)
                }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItems) {
            let items = photoItems
            guard !items.isEmpty else { return }
            photoItems = []
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let jpeg = ImageDownsampler.jpeg(from: data) {
                        pendingImages.append(jpeg)
                    }
                }
            }
        }
        .navigationTitle(store.chat(with: chatID)?.title ?? "Chat")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Si el chat quedó con una pregunta sin responder (flujo de cámara,
            // o un intento anterior que falló), se pide la respuesta al abrir.
            if messages.last?.role == .user && !isLoading {
                await requestAnswer()
            }
        }
    }

    // Miniaturas de las fotos adjuntas que todavía no se enviaron (✕ para quitar).
    @ViewBuilder
    private var pendingImagesBar: some View {
        if !pendingImages.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(pendingImages.enumerated()), id: \.offset) { index, data in
                        Image(uiImage: UIImage(data: data) ?? UIImage())
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    pendingImages.remove(at: index)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(.white, .black.opacity(0.6))
                                }
                                .offset(x: 5, y: -5)
                            }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 6)
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showCamera = true
                } label: {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 20))
                }
                .disabled(isLoading)
            }
            PhotosPicker(selection: $photoItems, maxSelectionCount: 5, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 20))
            }
            .disabled(isLoading)
            TextField("Repreguntar…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
            Button {
                Task { await sendDraft() }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
            }
            .disabled(isLoading ||
                      (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImages.isEmpty))
        }
        .padding()
    }

    private func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let jpegs = pendingImages   // ya vienen reducidos y en JPEG
        guard !text.isEmpty || !jpegs.isEmpty else { return }
        // Fotos sin texto → la app pone la instrucción de resolver por vos
        let messageText: String
        if text.isEmpty {
            messageText = jpegs.count > 1
                ? "Lee las imágenes (pueden ser partes del mismo ejercicio o varios ejercicios), resuélvelos y explica los pasos."
                : "Lee la imagen, identifica el tipo de ejercicio, resuélvelo y explica los pasos."
        } else {
            messageText = text
        }
        draft = ""
        pendingImages = []
        store.append(ChatMessage(role: .user, text: messageText, images: jpegs), to: chatID)
        await requestAnswer()
    }

    private func requestAnswer() async {
        isLoading = true
        errorMessage = nil
        do {
            try await AskService.requestAnswer(
                chatID: chatID, store: store, profile: profile, compact: false)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// Una burbuja de mensaje: foto arriba (si hay), texto abajo.
struct MessageBubble: View {
    let message: ChatMessage

    // Interpreta el Markdown de una línea (**negritas**, *cursivas*).
    private func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options))
            ?? AttributedString(text)
    }

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(message.images.enumerated()), id: \.offset) { _, data in
                    if let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                if !message.text.isEmpty {
                    // Texto normal a la izquierda; ecuaciones centradas con
                    // fuente serif, como en un libro de matemáticas.
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(message.text.answerLines) { line in
                            if line.isEquation {
                                Text(line.text)
                                    .font(.system(.title3, design: .serif))
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.vertical, 2)
                            } else {
                                Text(markdown(line.text))
                            }
                        }
                    }
                    .textSelection(.enabled)
                }
            }
            .padding(12)
            .background(
                message.role == .user ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 16))
            if message.role == .assistant { Spacer(minLength: 40) }
        }
        .padding(.horizontal)
    }
}
