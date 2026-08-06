//
//  HomeView.swift
//  WatchAI
//
//  Pantalla principal del iPhone: botón grande de cámara + lista de chats.
//

import SwiftUI
import PhotosUI

struct HomeView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var showCamera = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var pendingChatID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                cameraButton
                    .padding(.horizontal)
                    .padding(.top, 8)
                // Acceso a la galería (para screenshots o fotos ya tomadas).
                // Si no hay cámara, el botón grande ya ES la galería, así que no se repite.
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 5, matching: .images) {
                        Label("O elegir fotos de la galería (hasta 5)", systemImage: "photo.on.rectangle")
                            .font(.subheadline)
                    }
                }
                chatList
            }
            .navigationTitle("WatchAI")
            .toolbar {
                NavigationLink {
                    SettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
            }
            .navigationDestination(item: $pendingChatID) { id in
                ChatView(chatID: id, autoSend: true)
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker { image in
                    if let jpeg = ImageDownsampler.jpeg(from: image) {
                        handleNewJpegs([jpeg])
                    }
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItems) {
                let items = photoItems
                guard !items.isEmpty else { return }
                photoItems = []
                Task {
                    var jpegs: [Data] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let jpeg = ImageDownsampler.jpeg(from: data) {
                            jpegs.append(jpeg)
                        }
                    }
                    handleNewJpegs(jpegs)
                }
            }
        }
    }

    // El botón grande 📷. En el simulador no hay cámara, así que ahí
    // se convierte en un selector de fotos de la galería.
    @ViewBuilder
    private var cameraButton: some View {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button {
                showCamera = true
            } label: {
                cameraLabel
            }
        } else {
            PhotosPicker(selection: $photoItems, maxSelectionCount: 5, matching: .images) {
                cameraLabel
            }
        }
    }

    private var cameraLabel: some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.fill")
                .font(.system(size: 44))
            Text("Fotografiar ejercicio")
                .font(.headline)
        }
        // El contenido manda su propio color: sin esto hereda el de acento y,
        // sobre un vidrio tintado del mismo tono, desaparece.
        .foregroundStyle(.tint)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        // Vidrio neutro, sin tintar: deja pasar el fondo y se lee como cristal.
        // Tintado con el color de acento quedaba como un rectángulo plano.
        // .interactive() hace que responda al dedo mientras se mantiene apretado.
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
    }

    private var chatList: some View {
        List {
            ForEach(store.chats) { chat in
                NavigationLink {
                    ChatView(chatID: chat.id, autoSend: false)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(chat.title)
                            .font(.headline)
                            .lineLimit(1)
                        if let last = chat.messages.last {
                            Text(last.text)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
            .onDelete { offsets in
                store.delete(at: offsets)
            }
        }
        .listStyle(.plain)
        .overlay {
            if store.chats.isEmpty {
                ContentUnavailableView(
                    "Sin chats todavía",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Fotografiá un ejercicio o preguntá desde el Watch.")
                )
            }
        }
    }

    // Fotos nuevas → un solo chat con todas + instrucción fija → se abre y se envía solo.
    private func handleNewJpegs(_ jpegs: [Data]) {
        guard !jpegs.isEmpty else { return }
        let instruction = jpegs.count > 1
            ? "Lee las imágenes (pueden ser partes del mismo ejercicio o varios ejercicios), resuélvelos y explica los pasos."
            : "Lee la imagen, identifica el tipo de ejercicio, resuélvelo y explica los pasos."
        var chat = Chat(title: "Ejercicio 📷 \(Date().formatted(date: .abbreviated, time: .shortened))")
        chat.messages.append(ChatMessage(role: .user, text: instruction, images: jpegs))
        store.add(chat)
        pendingChatID = chat.id
    }
}

#Preview {
    HomeView()
        .environmentObject(ChatStore())
}
