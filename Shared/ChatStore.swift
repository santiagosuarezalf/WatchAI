//
//  ChatStore.swift
//  WatchAI
//
//  Almacén de conversaciones. Cada chat es SU PROPIO archivo JSON dentro de
//  Application Support/WatchAI/Chats/, así agregar un mensaje reescribe solo
//  ese chat y no el historial entero (que con fotos pesa megabytes).
//  Compartido entre iPhone y Watch.
//

import Foundation
import Combine

@MainActor
final class ChatStore: ObservableObject {
    @Published private(set) var chats: [Chat] = []

    /// Chats que se borraron acá ("lápidas"). Sin esta lista, el otro
    /// dispositivo —que todavía los tiene— nos los devolvería en el próximo
    /// sync y el chat borrado reaparecería solo.
    private(set) var deletedChatIDs: Set<UUID> = []

    /// Cuánto vale el permiso de "yo estoy pidiendo la respuesta" antes de
    /// que otro dispositivo pueda tomarlo. Cubre el caso de que la app que
    /// lo tomó se cierre a mitad de la consulta.
    private static let answerLease: TimeInterval = 90

    /// Avisa (al SyncManager) qué chats cambiaron, para mandar solo eso.
    var onChange: ((Set<UUID>) -> Void)?

    // MARK: - Ubicaciones en disco

    private var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WatchAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var chatsDirectory: URL {
        let dir = directory.appendingPathComponent("Chats", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var deletedURL: URL { directory.appendingPathComponent("deleted.json") }

    /// El archivo único de las versiones anteriores. Si existe, se migra y se borra.
    private var legacyURL: URL { directory.appendingPathComponent("chats.json") }

    private func url(for chatID: UUID) -> URL {
        chatsDirectory.appendingPathComponent("\(chatID.uuidString).json")
    }

    init() {
        load()
    }

    // MARK: - Lectura

    func chat(with id: UUID) -> Chat? {
        chats.first { $0.id == id }
    }

    // MARK: - Escritura

    func add(_ chat: Chat) {
        chats.insert(chat, at: 0)   // los más nuevos quedan arriba
        write(chat)
        onChange?([chat.id])
    }

    func append(_ message: ChatMessage, to chatID: UUID) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return }
        chats[index].messages.append(message)
        // Llegó la respuesta → el permiso deja de tener sentido
        if message.role == .assistant {
            chats[index].answeringSince = nil
        }
        write(chats[index])
        onChange?([chatID])
    }

    func delete(at offsets: IndexSet) {
        var removed: Set<UUID> = []
        // De mayor a menor para que los índices no se corran al ir borrando
        for index in offsets.sorted(by: >) where chats.indices.contains(index) {
            let id = chats[index].id
            deletedChatIDs.insert(id)
            removed.insert(id)
            try? FileManager.default.removeItem(at: url(for: id))
            chats.remove(at: index)
        }
        guard !removed.isEmpty else { return }
        saveDeleted()
        onChange?(removed)
    }

    // MARK: - Permiso para pedir la respuesta

    /// Intenta reservar el derecho a consultarle a la IA por este chat.
    /// Devuelve false si otro dispositivo (o esta misma vista, recreada) ya
    /// lo está haciendo, y así se evita pagar dos veces la misma pregunta.
    /// - force: lo usa el botón "Reintentar", donde el usuario pide explícitamente ir de nuevo.
    func claimAnswer(for chatID: UUID, force: Bool = false) -> Bool {
        guard let index = chats.firstIndex(where: { $0.id == chatID }) else { return false }
        if !force, let since = chats[index].answeringSince,
           Date().timeIntervalSince(since) < Self.answerLease {
            return false
        }
        chats[index].answeringSince = Date()
        write(chats[index])
        onChange?([chatID])
        return true
    }

    func releaseAnswer(for chatID: UUID) {
        guard let index = chats.firstIndex(where: { $0.id == chatID }),
              chats[index].answeringSince != nil else { return }
        chats[index].answeringSince = nil
        write(chats[index])
        onChange?([chatID])
    }

    // MARK: - Sincronización

    /// Mezcla los chats que llegan del otro dispositivo con los locales,
    /// a nivel de MENSAJES: agrega solo los mensajes que no estaban.
    /// Así el iPhone conserva sus fotos en alta resolución aunque el Watch
    /// le devuelva el mismo chat con miniaturas.
    /// - deleted: chats que el otro dispositivo borró; acá se borran también
    ///   y se recuerdan, para no revivirlos en el viaje de vuelta.
    func merge(_ incoming: [Chat], deleted incomingDeleted: [UUID] = []) {
        var touched: Set<UUID> = []

        // 1. Adoptar las lápidas del otro dispositivo
        var adopted = false
        for id in incomingDeleted where !deletedChatIDs.contains(id) {
            deletedChatIDs.insert(id)
            adopted = true
        }
        if adopted { saveDeleted() }

        // 2. Aplicar TODAS las lápidas conocidas a lo que tenemos
        for chat in chats where deletedChatIDs.contains(chat.id) {
            try? FileManager.default.removeItem(at: url(for: chat.id))
            touched.insert(chat.id)
        }
        chats.removeAll { deletedChatIDs.contains($0.id) }

        // 3. Recién ahí mezclar, ignorando lo que ya está borrado
        for incomingChat in incoming where !deletedChatIDs.contains(incomingChat.id) {
            if let index = chats.firstIndex(where: { $0.id == incomingChat.id }) {
                var mergedMessages = chats[index].messages
                var added = false
                for message in incomingChat.messages
                where !mergedMessages.contains(where: { $0.id == message.id }) {
                    mergedMessages.append(message)
                    added = true
                }
                if added {
                    mergedMessages.sort { $0.date < $1.date }
                    chats[index].messages = mergedMessages
                }
                // Si el otro dispositivo ya está esperando la respuesta, respetarlo;
                // si el chat ya terminó en respuesta, el permiso sobra.
                let previousLease = chats[index].answeringSince
                if chats[index].messages.last?.role == .assistant {
                    chats[index].answeringSince = nil
                } else if chats[index].answeringSince == nil {
                    chats[index].answeringSince = incomingChat.answeringSince
                }
                if added || previousLease != chats[index].answeringSince {
                    write(chats[index])
                    touched.insert(incomingChat.id)
                }
            } else {
                chats.append(incomingChat)
                write(incomingChat)
                touched.insert(incomingChat.id)
            }
        }

        // Solo avisamos (y re-sincronizamos) si algo cambió de verdad,
        // para que el ida y vuelta entre dispositivos se detenga solo.
        if !touched.isEmpty || adopted {
            chats.sort { $0.createdAt > $1.createdAt }
            onChange?(touched)
        }
    }

    // MARK: - Persistencia

    private func load() {
        if let data = try? Data(contentsOf: deletedURL),
           let ids = try? JSONDecoder().decode([UUID].self, from: data) {
            deletedChatIDs = Set(ids)
        }

        migrateLegacyFileIfNeeded()

        let decoder = JSONDecoder()
        let files = (try? FileManager.default.contentsOfDirectory(
            at: chatsDirectory, includingPropertiesForKeys: nil)) ?? []
        chats = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(Chat.self, from: data)
            }
            .filter { !deletedChatIDs.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Versiones anteriores guardaban todo en un solo chats.json. Se reparte
    /// en archivos por chat una única vez.
    ///
    /// El original NO se borra: se renombra a chats.json.bak. Son las
    /// conversaciones del usuario y esto corre una sola vez en la vida de la
    /// app; si algo saliera mal, el archivo sigue ahí para recuperarlo a mano.
    private func migrateLegacyFileIfNeeded() {
        guard let data = try? Data(contentsOf: legacyURL),
              let legacyChats = try? JSONDecoder().decode([Chat].self, from: data) else { return }

        // Si un solo chat no se puede escribir, se aborta y se deja todo como
        // estaba: mejor seguir leyendo el formato viejo que perder la mitad.
        for chat in legacyChats {
            guard let encoded = try? JSONEncoder().encode(chat),
                  (try? encoded.write(to: url(for: chat.id), options: .atomic)) != nil else { return }
        }

        let backup = legacyURL.appendingPathExtension("bak")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: legacyURL, to: backup)
    }

    private func write(_ chat: Chat) {
        guard let data = try? JSONEncoder().encode(chat) else { return }
        try? data.write(to: url(for: chat.id), options: .atomic)
    }

    private func saveDeleted() {
        guard let data = try? JSONEncoder().encode(Array(deletedChatIDs)) else { return }
        try? data.write(to: deletedURL, options: .atomic)
    }
}
