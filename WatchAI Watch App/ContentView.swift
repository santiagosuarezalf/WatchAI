//
//  ContentView.swift
//  WatchAI Watch App
//
//  Pantalla principal del reloj: botón para preguntar + lista de chats.
//

import SwiftUI
import PhotosUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var newChatID: UUID?

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    AskView()
                } label: {
                    Label("Nueva pregunta", systemImage: "mic.fill")
                        .font(.headline)
                        .foregroundStyle(.tint)
                }

                // Elegir fotos de las sincronizadas al reloj (Favoritas)
                // y mandarlas a resolver, como el flujo de cámara del iPhone.
                PhotosPicker(selection: $photoItems, maxSelectionCount: 4, matching: .images) {
                    Label("Resolver fotos", systemImage: "photo.fill")
                        .font(.headline)
                        .foregroundStyle(.tint)
                }

                Section("Chats") {
                    if store.chats.isEmpty {
                        Text("Sin chats todavía")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.chats) { chat in
                        NavigationLink {
                            ChatDetailView(chatID: chat.id, autoSend: false)
                        } label: {
                            Text(chat.title)
                                .lineLimit(2)
                        }
                    }
                    .onDelete { offsets in
                        store.delete(at: offsets)
                    }
                }
            }
            .navigationTitle("WatchAI")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        WatchSettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .navigationDestination(item: $newChatID) { id in
                ChatDetailView(chatID: id, autoSend: true)
            }
            .onChange(of: photoItems) {
                handlePhotos()
            }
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
                // Las fotos del reloj ya vienen achicadas por watchOS.
                // Solo recomprimimos si pesa mucho; si no, va tal cual
                // (recomprimir un JPEG chico solo le quita calidad).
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
            var chat = Chat(title: "Ejercicio 📷 \(Date().formatted(date: .abbreviated, time: .shortened))")
            chat.messages.append(ChatMessage(role: .user, text: instruction, images: jpegs))
            store.add(chat)
            newChatID = chat.id
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(ChatStore())
}
