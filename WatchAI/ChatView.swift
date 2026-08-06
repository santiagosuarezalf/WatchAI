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
    @State private var streamingText = ""   // respuesta a medio llegar
    @FocusState private var isInputFocused: Bool
    @State private var pendingImages: [PendingImage] = []   // fotos adjuntas sin enviar (JPEG listos)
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
                            if streamingText.isEmpty {
                                HStack {
                                    ProgressView()
                                    Text("Pensando…")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal)
                            } else {
                                // La respuesta mientras se está escribiendo. Se ve
                                // igual que una ya guardada, así no "salta" al terminar.
                                MessageBubble(message: ChatMessage(role: .assistant,
                                                                   text: streamingText))
                                    .id(Self.streamingAnchor)
                            }
                        }
                    }
                    .padding(.vertical)
                    // Tocar la conversación también cierra el teclado. Va como
                    // gesto simultáneo para no pisar la selección de texto de
                    // las burbujas, que se activa con pulsación larga.
                    .simultaneousGesture(TapGesture().onEnded {
                        isInputFocused = false
                    })
                }
                // Abrir un chat existente muestra lo último, como cualquier app
                // de mensajes. El .onChange de abajo solo actúa cuando llega o
                // se envía un mensaje, así que sin esto arrancaba arriba.
                .defaultScrollAnchor(.bottom)
                // Arrastrar hacia abajo baja el teclado siguiendo el dedo,
                // como en Mensajes. Sin esto no había ninguna forma de cerrarlo.
                .scrollDismissesKeyboard(.interactively)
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

            if let errorMessage {
                VStack(spacing: 6) {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                    // La pregunta ya está en el chat, solo falta la respuesta
                    if messages.last?.role == .user && !isLoading {
                        Button {
                            Task { await requestAnswer(force: true) }
                        } label: {
                            Label("Reintentar", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.glass)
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
                    pendingImages.append(PendingImage(data: jpeg))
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
                        pendingImages.append(PendingImage(data: jpeg))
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
                    ForEach(pendingImages) { item in
                        Image(uiImage: UIImage(data: item.data) ?? UIImage())
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    pendingImages.removeAll { $0.id == item.id }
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

    // Los controles van dentro de un GlassEffectContainer: es lo que hace que
    // las piezas de vidrio cercanas se reconozcan entre sí y se fundan al
    // acercarse, en vez de ser cuatro burbujas sueltas.
    private var inputBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 18))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass)
                    .disabled(isLoading)
                }
                PhotosPicker(selection: $photoItems, maxSelectionCount: 5, matching: .images) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 18))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .disabled(isLoading)
                TextField("Repreguntar…", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($isInputFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .glassEffect(.regular, in: .capsule)
                Button {
                    Task { await sendDraft() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glassProminent)
                .disabled(isLoading ||
                          (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImages.isEmpty))
            }
        }
        .padding()
    }

    private func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let jpegs = pendingImages.map(\.data)   // ya vienen reducidos y en JPEG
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
        // Lo pidió el usuario acá y ahora → se pregunta sí o sí
        await requestAnswer(force: true)
    }

    /// - force: true cuando el usuario lo pide explícitamente (enviar, reintentar).
    ///   Si es false, se cede el turno cuando el otro dispositivo ya está preguntando.
    private func requestAnswer(force: Bool = false) async {
        guard store.claimAnswer(for: chatID, force: force) else { return }
        isLoading = true
        errorMessage = nil
        streamingText = ""
        do {
            try await AskService.streamAnswer(
                chatID: chatID, store: store, profile: profile, compact: false) { piece in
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

/// Una foto adjunta todavía sin enviar. Lleva identidad propia para que al
/// borrar una del medio SwiftUI no se confunda de miniatura (el índice no sirve:
/// se corre al eliminar).
struct PendingImage: Identifiable {
    let id = UUID()
    let data: Data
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
