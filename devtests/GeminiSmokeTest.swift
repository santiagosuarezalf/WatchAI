//
//  GeminiSmokeTest.swift — prueba de consola (NO forma parte de la app)
//
//  Compilar y correr desde la raíz del proyecto:
//    swiftc -parse-as-library Shared/*.swift devtests/GeminiSmokeTest.swift -o /tmp/gemini_smoke
//    GEMINI_API_KEY=$(security find-generic-password -s gemini-api-key -w) /tmp/gemini_smoke [ruta_imagen.png]
//

import Foundation

@main
struct GeminiSmokeTest {
    static func main() async {
        guard let key = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !key.isEmpty else {
            print("❌ Falta la variable GEMINI_API_KEY")
            exit(1)
        }
        let client = GeminiClient(apiKey: key)
        let system = "Eres un asistente académico. Responde en español, breve y claro."

        // Prueba 1: pregunta de texto
        do {
            print("— Prueba 1: pregunta de texto…")
            let answer = try await client.ask(
                messages: [ChatMessage(role: .user, text: "¿Cuál es la derivada de x²? Responde en una línea.")],
                system: system)
            print("✅ Gemini respondió: \(answer)")
        } catch {
            print("❌ Falló la prueba de texto: \(error.localizedDescription)")
            exit(1)
        }

        // Prueba 2: pregunta con imagen (si se pasó una ruta como argumento)
        let args = CommandLine.arguments
        if args.count > 1 {
            do {
                print("— Prueba 2: pregunta con imagen (\(args[1]))…")
                let imageData = try Data(contentsOf: URL(fileURLWithPath: args[1]))
                let answer = try await client.ask(
                    messages: [ChatMessage(role: .user,
                                           text: "Lee la imagen y resuelve el ejercicio paso a paso.",
                                           images: [imageData])],
                    system: system)
                print("✅ Gemini leyó la imagen y respondió:\n\(answer)")
            } catch {
                print("❌ Falló la prueba de imagen: \(error.localizedDescription)")
                exit(1)
            }
        }
        print("🎉 Pruebas completadas.")
    }
}
