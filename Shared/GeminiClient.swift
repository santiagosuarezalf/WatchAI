//
//  GeminiClient.swift
//  WatchAI
//
//  Cliente REST para la API de Gemini (generativelanguage.googleapis.com).
//  Sin librerías externas: URLSession + Codable.
//

import Foundation

struct GeminiClient: LLMClient {
    let apiKey: String
    var model = "gemini-2.5-flash"

    /// Modelos a los que saltar cuando el principal no contesta. La saturación
    /// de Gemini le pega a un modelo por vez, así que cambiar de modelo
    /// destraba mucho más rápido que insistirle al mismo.
    static let fallbackModels = ["gemini-3.7-flash", "gemini-3.1-flash-lite"]

    /// El modelo elegido primero y los respaldos después, sin repetirlo.
    private var modelsToTry: [String] {
        [model] + Self.fallbackModels.filter { $0 != model }
    }

    /// Espera antes del reintento número `attempt`: creciente, para no
    /// golpear a un servidor que ya avisó que no da abasto.
    private static func backoff(beforeAttempt attempt: Int) -> Duration {
        .seconds(attempt == 1 ? 1 : 3)
    }

    /// Errores que dependen del momento y no del pedido: vale reintentarlos.
    /// Una key mala o un filtro de seguridad van a fallar igual siempre.
    private static func isTransient(_ error: Error) -> Bool {
        guard let llmError = error as? LLMError else { return false }
        switch llmError {
        case .overloaded, .rateLimited, .network, .emptyResponse, .modelUnavailable:
            return true
        case .server(let code, _):
            return code >= 500
        default:
            return false
        }
    }

    /// Arma el pedido HTTP. `endpoint` distingue la respuesta de una sola vez
    /// (`generateContent`) de la que llega por fragmentos (`streamGenerateContent`).
    private func makeRequest(messages: [ChatMessage], system: String,
                             endpoint: String, model: String) throws -> URLRequest {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):\(endpoint)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 90
        request.httpBody = try JSONEncoder().encode(GeminiRequest(messages: messages, system: system))
        return request
    }

    /// Traduce el código HTTP al error de la app. No lanza nada si es 200.
    private static func validate(status: Int, body: Data, model: String) throws {
        switch status {
        case 200:
            return
        case 400, 401, 403:
            // Con key mala, Gemini responde 400 con "API key not valid"
            let message = errorMessage(in: body)
            if status != 400 || message.localizedCaseInsensitiveContains("api key") {
                throw LLMError.invalidAPIKey
            }
            throw LLMError.server(code: status, message: message)
        case 404:
            // Google retira modelos viejos (le pasó a gemini-2.5-flash-lite):
            // el 404 acá significa "este modelo ya no existe", no "ruta mala".
            throw LLMError.modelUnavailable(model)
        case 429:
            throw LLMError.rateLimited
        case 503:
            throw LLMError.overloaded
        default:
            throw LLMError.server(code: status, message: errorMessage(in: body))
        }
    }

    /// Pide la respuesta completa, reintentando con los modelos de respaldo
    /// mientras el error sea pasajero (saturación, cuota, red).
    func ask(messages: [ChatMessage], system: String) async throws -> String {
        guard !apiKey.isEmpty else { throw LLMError.noAPIKey }

        var lastError: Error = LLMError.overloaded
        for (attempt, candidateModel) in modelsToTry.enumerated() {
            try Task.checkCancellation()
            if attempt > 0 {
                try await Task.sleep(for: Self.backoff(beforeAttempt: attempt))
            }
            do {
                return try await askOnce(messages: messages, system: system,
                                         model: candidateModel)
            } catch let error where Self.isTransient(error) {
                lastError = error
            }
        }
        throw lastError
    }

    /// Un único intento contra un modelo concreto.
    private func askOnce(messages: [ChatMessage], system: String,
                         model: String) async throws -> String {
        let request = try makeRequest(messages: messages, system: system,
                                      endpoint: "generateContent", model: model)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }

        try Self.validate(status: (response as? HTTPURLResponse)?.statusCode ?? 0,
                          body: data, model: model)

        let decoded = try JSONDecoder().decode(GeminiResponse.self, from: data)

        if let reason = decoded.promptFeedback?.blockReason, !reason.isEmpty {
            throw LLMError.blockedBySafety
        }
        guard let candidate = decoded.candidates?.first else {
            throw LLMError.emptyResponse
        }
        if candidate.finishReason == "SAFETY" {
            throw LLMError.blockedBySafety
        }
        let text = (candidate.content?.parts ?? [])
            .compactMap { $0.text }
            .joined()
        guard !text.isEmpty else { throw LLMError.emptyResponse }
        return text
    }

    /// Respuesta por fragmentos. Gemini la manda como Server-Sent Events:
    /// una línea `data: {...}` por pedazo, cada una con el mismo formato JSON
    /// que la respuesta completa pero con solo un trozo de texto adentro.
    func stream(messages: [ChatMessage], system: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard !apiKey.isEmpty else { throw LLMError.noAPIKey }

                    var lastError: Error = LLMError.overloaded
                    for (attempt, candidateModel) in modelsToTry.enumerated() {
                        try Task.checkCancellation()
                        if attempt > 0 {
                            try await Task.sleep(for: Self.backoff(beforeAttempt: attempt))
                        }
                        do {
                            try await streamOnce(messages: messages, system: system,
                                                 model: candidateModel, into: continuation)
                            continuation.finish()
                            return
                        } catch let failure as StreamFailure {
                            // Con texto ya en pantalla no se puede reintentar:
                            // la respuesta quedaría cortada y pegada con otra.
                            guard !failure.yieldedText,
                                  Self.isTransient(failure.underlying) else {
                                throw failure.underlying
                            }
                            lastError = failure.underlying
                        }
                    }
                    throw lastError
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // Si la vista desaparece y el consumidor suelta el stream,
            // se corta también la petición HTTP.
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Un intento fallido de streaming, con el dato que decide si se puede
    /// reintentar: si alcanzó a salir texto en pantalla o no.
    private struct StreamFailure: Error {
        let underlying: Error
        let yieldedText: Bool
    }

    /// Un único intento de streaming contra un modelo concreto. Todo lo que
    /// falle sale envuelto en `StreamFailure` para que el que reintenta sepa
    /// si ya se emitió texto.
    private func streamOnce(messages: [ChatMessage], system: String, model: String,
                            into continuation: AsyncThrowingStream<String, Error>.Continuation) async throws {
        var receivedAnything = false
        do {
            let request = try makeRequest(messages: messages, system: system,
                                          endpoint: "streamGenerateContent?alt=sse", model: model)

            let bytes: URLSession.AsyncBytes
            let response: URLResponse
            do {
                (bytes, response) = try await URLSession.shared.bytes(for: request)
            } catch {
                throw LLMError.network(error.localizedDescription)
            }

            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                // El cuerpo del error también llega en streaming: juntarlo
                // entero para poder leer el mensaje que explica qué pasó.
                var body = Data()
                for try await byte in bytes { body.append(byte) }
                try Self.validate(status: status, body: body, model: model)
                return
            }

            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let json = line.dropFirst("data:".count)
                    .trimmingCharacters(in: .whitespaces)
                guard let chunkData = json.data(using: .utf8),
                      let chunk = try? JSONDecoder().decode(GeminiResponse.self, from: chunkData)
                else { continue }

                if let reason = chunk.promptFeedback?.blockReason, !reason.isEmpty {
                    throw LLMError.blockedBySafety
                }
                if chunk.candidates?.first?.finishReason == "SAFETY" {
                    throw LLMError.blockedBySafety
                }
                let piece = (chunk.candidates?.first?.content?.parts ?? [])
                    .compactMap { $0.text }
                    .joined()
                if !piece.isEmpty {
                    receivedAnything = true
                    continuation.yield(piece)
                }
            }

            guard receivedAnything else { throw LLMError.emptyResponse }
        } catch {
            throw StreamFailure(underlying: error, yieldedText: receivedAnything)
        }
    }

    private static func errorMessage(in data: Data) -> String {
        (try? JSONDecoder().decode(GeminiErrorEnvelope.self, from: data))?.error.message ?? "sin detalle"
    }
}

// MARK: - JSON que viaja hacia la API (request)

private struct GeminiRequest: Encodable {
    let contents: [Content]
    let systemInstruction: SystemInstruction

    init(messages: [ChatMessage], system: String) {
        systemInstruction = SystemInstruction(parts: [Part(text: system)])
        contents = messages.map { message in
            var parts: [Part] = []
            for imageData in message.images {
                parts.append(Part(inlineData: InlineData(mimeType: "image/jpeg",
                                                         data: imageData.base64EncodedString())))
            }
            if !message.text.isEmpty {
                parts.append(Part(text: message.text))
            }
            // Gemini llama "model" al asistente
            return Content(role: message.role == .user ? "user" : "model", parts: parts)
        }
    }

    struct SystemInstruction: Encodable { let parts: [Part] }
    struct Content: Encodable { let role: String; let parts: [Part] }
    struct Part: Encodable {
        var text: String? = nil
        var inlineData: InlineData? = nil
    }
    struct InlineData: Encodable { let mimeType: String; let data: String }
}

// MARK: - JSON que vuelve de la API (response)

private struct GeminiResponse: Decodable {
    let candidates: [Candidate]?
    let promptFeedback: PromptFeedback?

    struct Candidate: Decodable {
        let content: Content?
        let finishReason: String?
    }
    struct Content: Decodable { let parts: [Part]? }
    struct Part: Decodable { let text: String? }
    struct PromptFeedback: Decodable { let blockReason: String? }
}

private struct GeminiErrorEnvelope: Decodable {
    let error: APIError
    struct APIError: Decodable { let message: String }
}
