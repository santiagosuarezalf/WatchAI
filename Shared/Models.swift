//
//  Models.swift
//  WatchAI
//
//  Modelos compartidos entre la app de iPhone y la del Watch.
//

import Foundation

// Proveedor de IA. Por ahora Gemini; Claude se activa en la Fase 7.
enum Provider: String, Codable, CaseIterable {
    case gemini
    case claude
}

// Quién escribió el mensaje.
enum Role: String, Codable {
    case user       // quien pregunta
    case assistant  // la IA
}

// Un mensaje dentro de un chat. Puede tener texto y/o varias fotos (JPEG).
struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID
    var role: Role
    var text: String
    var images: [Data]   // fotos de ejercicios, comprimidas a JPEG
    var date: Date

    init(id: UUID = UUID(), role: Role, text: String,
         images: [Data] = [], date: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.images = images
        self.date = date
    }

    // Codable a mano para migrar chats viejos, que guardaban UNA sola
    // imagen bajo la clave "imageData".
    private enum CodingKeys: String, CodingKey {
        case id, role, text, images, imageData, date
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        date = try c.decode(Date.self, forKey: .date)
        images = try c.decodeIfPresent([Data].self, forKey: .images) ?? []
        if images.isEmpty,
           let legacy = try c.decodeIfPresent(Data.self, forKey: .imageData) {
            images = [legacy]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(role, forKey: .role)
        try c.encode(text, forKey: .text)
        try c.encode(images, forKey: .images)
        try c.encode(date, forKey: .date)
    }
}

// Una conversación completa.
struct Chat: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var messages: [ChatMessage] = []
    var createdAt = Date()

    /// Marca de "alguien ya está esperando la respuesta de la IA para este chat".
    /// Viaja en la sincronización para que el iPhone y el Watch no pregunten
    /// lo mismo dos veces. Es una fecha (y no un Bool) para que el permiso
    /// venza solo si el dispositivo que lo tomó se cerró a mitad de camino.
    var answeringSince: Date?
}
