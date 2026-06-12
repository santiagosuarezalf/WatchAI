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

    func ask(messages: [ChatMessage], system: String) async throws -> String {
        guard !apiKey.isEmpty else { throw LLMError.noAPIKey }

        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 60
        request.httpBody = try JSONEncoder().encode(GeminiRequest(messages: messages, system: system))

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            break
        case 400, 401, 403:
            // Con key mala, Gemini responde 400 con "API key not valid"
            let message = Self.errorMessage(in: data)
            if status != 400 || message.localizedCaseInsensitiveContains("api key") {
                throw LLMError.invalidAPIKey
            }
            throw LLMError.server(code: status, message: message)
        case 429:
            throw LLMError.rateLimited
        case 503:
            throw LLMError.overloaded
        default:
            throw LLMError.server(code: status, message: Self.errorMessage(in: data))
        }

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
