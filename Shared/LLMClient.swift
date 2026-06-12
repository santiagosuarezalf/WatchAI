//
//  LLMClient.swift
//  WatchAI
//
//  Protocolo común para cualquier proveedor de IA (Gemini hoy, Claude mañana).
//  Las vistas hablan con "un LLMClient" sin saber cuál hay detrás.
//

import Foundation

protocol LLMClient {
    /// Manda la conversación completa (con el system prompt) y devuelve la respuesta de la IA.
    func ask(messages: [ChatMessage], system: String) async throws -> String
}

// Errores con mensajes claros, listos para mostrar en pantalla.
enum LLMError: LocalizedError {
    case noAPIKey
    case invalidAPIKey
    case rateLimited
    case overloaded
    case network(String)
    case blockedBySafety
    case emptyResponse
    case server(code: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "No hay API key configurada. Agregala en Ajustes."
        case .invalidAPIKey:
            return "La API key no es válida. Revisala en Ajustes."
        case .rateLimited:
            return "Límite de uso alcanzado (capa gratuita). Esperá un minuto y volvé a intentar."
        case .overloaded:
            return "Los servidores de Gemini están saturados ahora mismo. Esperá unos segundos y reintentá."
        case .network(let detail):
            return "Problema de conexión: \(detail)"
        case .blockedBySafety:
            return "Gemini bloqueó la respuesta por sus filtros de seguridad. Reformulá la pregunta."
        case .emptyResponse:
            return "La IA devolvió una respuesta vacía. Intentá de nuevo."
        case .server(let code, let message):
            return "Error del servidor (\(code)): \(message)"
        }
    }
}
