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

    /// Lo mismo, pero entregando la respuesta de a pedazos a medida que se genera.
    /// Una resolución paso a paso tarda 10-20 segundos: verla aparecer cambia
    /// por completo la sensación de espera, sobre todo en el reloj.
    func stream(messages: [ChatMessage], system: String) -> AsyncThrowingStream<String, Error>
}

extension LLMClient {
    /// Respaldo para un proveedor que todavía no tenga streaming: se espera
    /// la respuesta entera y se entrega de una sola vez.
    func stream(messages: [ChatMessage], system: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    continuation.yield(try await ask(messages: messages, system: system))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

// Errores con mensajes claros, listos para mostrar en pantalla.
enum LLMError: LocalizedError {
    case noAPIKey
    case invalidAPIKey
    case rateLimited
    case overloaded
    case modelUnavailable(String)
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
        case .modelUnavailable(let model):
            return "El modelo \(model) ya no está disponible. Hay que actualizarlo en GeminiClient."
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
