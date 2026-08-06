//
//  SyncManager.swift
//  WatchAI
//
//  Sincronización iPhone ⇄ Watch vía WatchConnectivity. El mismo código corre
//  en ambos dispositivos: cuando los chats cambian acá, se empujan allá.
//
//  - Canal rápido: sendMessageData (cuando la otra app está activa).
//  - Respaldo garantizado: transferFile (cola que sobrevive cierres de app).
//  - API key: updateApplicationContext (siempre entrega la versión más nueva).
//
//  Se manda SOLO lo que cambió. El envío completo queda para cuando la sesión
//  se activa, que es cuando el otro lado puede haberse perdido algo (o ser
//  un reloj nuevo, recién emparejado).
//

import Foundation
import Combine
import WatchConnectivity
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class SyncManager: NSObject, ObservableObject {
    private let store: ChatStore
    private var session: WCSession { WCSession.default }
    private var syncTask: Task<Void, Never>?

    /// Chats tocados desde el último envío. Se vacía al mandar.
    private var dirtyChatIDs: Set<UUID> = []
    /// Cuando es true, el próximo envío lleva el historial completo.
    private var needsFullSync = true

    init(store: ChatStore) {
        self.store = store
        super.init()
        guard WCSession.isSupported() else { return }
        session.delegate = self
        session.activate()
        store.onChange = { [weak self] changed in
            self?.scheduleSync(dirty: changed)
        }
    }

    /// Espera medio segundo antes de mandar, para agrupar cambios seguidos
    /// (ej.: la pregunta y su respuesta viajan en un solo envío).
    func scheduleSync(dirty: Set<UUID> = [], full: Bool = false) {
        if full { needsFullSync = true }
        dirtyChatIDs.formUnion(dirty)
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            self?.sendChats()
        }
    }

    /// Manda la API key al otro dispositivo (se guarda en su Keychain al llegar).
    func sendAPIKey(_ key: String) {
        guard WCSession.isSupported() else { return }
        try? session.updateApplicationContext(["apiKey": key])
    }

    // Límite práctico de sendMessageData (~65 KB). Por encima, hay que
    // partir el envío o caer a transferencia de archivo.
    private static let fastChannelLimit = 60_000

    private func sendChats() {
        guard session.activationState == .activated else { return }

        let full = needsFullSync
        // Para sincronizar, las fotos viajan como miniaturas: el otro
        // dispositivo no necesita los 2048 px (el original queda donde se tomó).
        let selected = full ? store.chats : store.chats.filter { dirtyChatIDs.contains($0.id) }
        let deleted = Array(store.deletedChatIDs)
        guard !selected.isEmpty || !deleted.isEmpty else { return }

        let payload = SyncPayload(chats: selected.map { syncCopy(of: $0) },
                                  deletedChatIDs: deleted)
        guard let data = try? JSONEncoder().encode(payload) else { return }

        // A partir de acá se considera entregado: si el canal falla, el
        // envío completo al reactivar la sesión vuelve a poner todo al día.
        needsFullSync = false
        dirtyChatIDs.removeAll()

        if session.isReachable {
            if data.count < Self.fastChannelLimit {
                session.sendMessageData(data, replyHandler: nil) { [weak self] _ in
                    Task { @MainActor in self?.sendChatsAsFile(data) }
                }
            } else {
                // Demasiado grande junto → va de a un chat por vez
                for chat in payload.chats {
                    sendSingleChat(chat, deleted: deleted)
                }
            }
        } else {
            // La otra app no está activa → cola garantizada por archivo.
            // (OJO: entre simuladores este canal no se entrega; en
            // dispositivos reales funciona.)
            sendChatsAsFile(data)
        }
    }

    private func sendSingleChat(_ chat: Chat, deleted: [UUID]) {
        if let data = try? JSONEncoder().encode(SyncPayload(chats: [chat], deletedChatIDs: deleted)),
           data.count < Self.fastChannelLimit {
            session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
        } else if let data = try? JSONEncoder().encode(
            SyncPayload(chats: [strippedOfImages(chat)], deletedChatIDs: deleted)),
                  data.count < Self.fastChannelLimit {
            // Ni con miniaturas cabe → viaja al menos el texto completo
            session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Copia del chat con las fotos achicadas a miniatura para el viaje.
    private func syncCopy(of chat: Chat) -> Chat {
        var copy = chat
        copy.messages = chat.messages.map { message in
            var m = message
            m.images = message.images.map { ImageDownsampler.thumbnail($0) }
            return m
        }
        return copy
    }

    private func strippedOfImages(_ chat: Chat) -> Chat {
        var copy = chat
        copy.messages = chat.messages.map { message in
            var m = message
            m.images = []
            return m
        }
        return copy
    }

    private func sendChatsAsFile(_ data: Data) {
        // Solo importa el estado más nuevo: cancela envíos viejos en cola
        for transfer in session.outstandingFileTransfers {
            transfer.cancel()
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chats-sync-\(UUID().uuidString).json")
        guard (try? data.write(to: url)) != nil else { return }
        session.transferFile(url, metadata: ["type": "chats"])
    }

    private func receiveChats(_ data: Data) {
        if let payload = try? JSONDecoder().decode(SyncPayload.self, from: data) {
            store.merge(payload.chats, deleted: payload.deletedChatIDs)
        } else if let legacy = try? JSONDecoder().decode([Chat].self, from: data) {
            // Formato anterior (un array de chats pelado), por si el otro
            // dispositivo todavía tiene una versión vieja instalada.
            store.merge(legacy)
        }
    }

    /// El iPhone es el dueño de la API key: se la reenvía al reloj cada vez
    /// que la sesión se activa. Así un Watch recién emparejado la recibe sin
    /// que haya que volver a pegarla a mano en Ajustes.
    private func resendAPIKeyIfOwner() {
#if os(iOS)
        guard let key = KeychainStore.read(KeychainStore.geminiKeyName), !key.isEmpty else { return }
        sendAPIKey(key)
#endif
    }
}

/// Lo que viaja en cada sincronización: los chats y las lápidas de los borrados.
struct SyncPayload: Codable {
    var chats: [Chat]
    var deletedChatIDs: [UUID] = []
}

// Los métodos del delegate llegan en un hilo secundario → nonisolated,
// y adentro saltamos al MainActor para tocar el store.
extension SyncManager: WCSessionDelegate {

    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in
            self.resendAPIKeyIfOwner()
            self.scheduleSync(full: true)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.scheduleSync() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        Task { @MainActor in self.receiveChats(messageData) }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // OJO: el archivo se borra al salir de este método → leerlo YA
        guard file.metadata?["type"] as? String == "chats",
              let data = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in self.receiveChats(data) }
    }

    nonisolated func session(_ session: WCSession,
                             didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let key = applicationContext["apiKey"] as? String, !key.isEmpty else { return }
        Task { @MainActor in
            KeychainStore.save(key, for: KeychainStore.geminiKeyName)
        }
    }

#if os(iOS)
    // Requeridos solo en iPhone (manejan el cambio de Watch emparejado)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        // Se cambió el reloj emparejado → hay que reenviarle todo al nuevo
        Task { @MainActor in
            self.resendAPIKeyIfOwner()
            self.scheduleSync(full: true)
        }
    }
#endif
}
