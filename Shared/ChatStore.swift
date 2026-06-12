//
//  ChatStore.swift
//  WatchAI
//
//  Almacén de conversaciones. Guarda los chats como JSON en Application Support
//  para que sobrevivan al cerrar la app. Compartido entre iPhone y Watch.
//

import Foundation
import Combine

@MainActor
final class ChatStore: ObservableObject {
    @Published private(set) var chats: [Chat] = []

    // Avisa (al SyncManager) cada vez que los chats cambian.
    var onChange: (() -> Void)?

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WatchAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("chats.json")
    }

    init() {
        load()
    }

    func chat(with id: UUID) -> Chat? {
        chats.first { $0.id == id }
    }

    func add(_ chat: Chat) {
        chats.insert(chat, at: 0)   // los más nuevos quedan arriba
        save()
    }

    func append(_ message: ChatMessage, to chatID: UUID) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return }
        chats[index].messages.append(message)
        save()
    }

    func delete(at offsets: IndexSet) {
        // De mayor a menor para que los índices no se corran al ir borrando
        for index in offsets.sorted(by: >) where chats.indices.contains(index) {
            chats.remove(at: index)
        }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        chats = (try? JSONDecoder().decode([Chat].self, from: data)) ?? []
    }

    /// Mezcla los chats que llegan del otro dispositivo con los locales,
    /// a nivel de MENSAJES: agrega solo los mensajes que no estaban.
    /// Así el iPhone conserva sus fotos en alta resolución aunque el Watch
    /// le devuelva el mismo chat con miniaturas.
    func merge(_ incoming: [Chat]) {
        var changed = false
        for incomingChat in incoming {
            if let index = chats.firstIndex(where: { $0.id == incomingChat.id }) {
                var mergedMessages = chats[index].messages
                for message in incomingChat.messages
                where !mergedMessages.contains(where: { $0.id == message.id }) {
                    mergedMessages.append(message)
                    changed = true
                }
                if mergedMessages.count != chats[index].messages.count {
                    mergedMessages.sort { $0.date < $1.date }
                    chats[index].messages = mergedMessages
                }
            } else {
                chats.append(incomingChat)
                changed = true
            }
        }
        // Solo guardamos (y re-sincronizamos) si algo cambió de verdad,
        // para que el ida y vuelta entre dispositivos se detenga solo.
        if changed {
            chats.sort { $0.createdAt > $1.createdAt }
            save()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(chats) else { return }
        try? data.write(to: fileURL, options: .atomic)
        onChange?()
    }
}
