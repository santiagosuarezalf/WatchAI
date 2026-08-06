# WatchAI ⌚🤖

**Tu asistente académico de IA en la muñeca.** App nativa de iPhone + Apple Watch para
resolver ejercicios universitarios: fotografiás el ejercicio con el iPhone (o preguntás
por voz desde el reloj) y la IA te devuelve la solución **paso a paso**, sincronizada
al instante entre ambos dispositivos.

> Proyecto personal de [Santiago Suarez](https://github.com/santiagosuarezalf) —
> estudiante de Ingeniería en Sistemas y Computación. Construido en SwiftUI,
> **sin dependencias externas**.

## ✨ Funcionalidades

| | iPhone 📱 | Apple Watch ⌚ |
|---|---|---|
| Preguntar por texto | ✅ | ✅ (dictado, garabato o teclado) |
| Fotografiar ejercicio con la cámara | ✅ (hasta 3072px, lee hojas completas) | — |
| Resolver fotos de la galería | ✅ (selección múltiple, hasta 5) | ✅ (fotos sincronizadas/Favoritos, hasta 4) |
| Adjuntar fotos dentro de un chat existente | ✅ | ✅ |
| Historial de chats | ✅ | ✅ (espejado desde el iPhone) |
| Sincronización en tiempo real | ✅ WatchConnectivity | ✅ |
| Respuestas en streaming | ✅ | ✅ |
| Interfaz Liquid Glass (iOS/watchOS 26) | ✅ | ✅ |

### El "cerebro de instrucciones"

Un system prompt cuidadosamente diseñado hace que la IA interprete **qué tipo de
pregunta es** y responda en consecuencia:

- **Ejercicio de matemáticas** → resolución paso a paso, justificando cada regla aplicada.
- **Pregunta de teoría/investigación** → respuesta completa y organizada.
- **Opción múltiple** → cuál es la correcta, por qué, y por qué las otras no.
- **Fotos** → primero *transcribe* lo que leyó (para verificar), y si la imagen no se
  lee, lo dice en vez de inventar contenido.
- **Perfil académico editable** (materias del semestre) que calibra todas las respuestas.
- En el Watch las respuestas llegan más compactas; en el iPhone con el detalle completo.

### Matemáticas legibles sin LaTeX

Las respuestas se muestran con símbolos Unicode (`x²`, `√x`, `≠`, `2x/2`) y las
ecuaciones van centradas en tipografía serif, estilo libro. Un limpiador
(`Shared/TextFormatting.swift`) traduce cualquier LaTeX que se escape
(`\frac{2x}{2}` → `2x/2`).

## 🏗 Arquitectura

```
WatchAI/
├── WatchAI/                 ← app iOS (SwiftUI)
│   ├── HomeView             ← botón de cámara + lista de chats
│   ├── ChatView             ← conversación, adjuntos, reintentos
│   ├── CameraPicker         ← cámara del sistema
│   └── SettingsView         ← API key (Keychain), perfil académico
├── WatchAI Watch App/       ← app watchOS (SwiftUI)
│   ├── AskView              ← preguntar por voz/texto
│   ├── ChatDetailView       ← leer/repreguntar desde el reloj
│   └── WatchSettingsView    ← respaldo de API key
├── Shared/                  ← código compartido entre ambos targets
│   ├── Models               ← Chat, ChatMessage (texto + imágenes)
│   ├── LLMClient            ← protocolo: cualquier IA es intercambiable
│   ├── GeminiClient         ← REST a Gemini 2.5 Flash (URLSession, sin SDKs)
│   ├── ChatStore            ← un archivo JSON por chat + merge con lápidas
│   ├── SyncManager          ← WatchConnectivity (envío incremental + cola garantizada)
│   ├── ImageDownsampler     ← reducción con ImageIO (HEIC/HDR-safe), ambas plataformas
│   ├── SystemPrompt         ← el "cerebro de instrucciones"
│   └── KeychainStore        ← la API key nunca toca un archivo
├── design/                  ← fuentes SVG del ícono (fuera del build)
└── devtests/                ← smoke test de consola (pregunta real a la API)
```

Decisiones de diseño:

- **`LLMClient` como protocolo**: cambiar de Gemini a Claude (u otro) es implementar
  un struct nuevo — el resto de la app no se entera. *(Switch de proveedor: roadmap.)*
- **Sync con merge a nivel de mensajes**: cada dispositivo agrega solo lo que le falta;
  nunca pisa datos. Las fotos viajan como miniaturas (el original queda en el dispositivo
  que las tomó). Se manda solo lo que cambió; el envío completo queda para cuando la
  sesión se activa, que es cuando el otro lado puede haberse perdido algo.
- **Borrados con lápidas**: al eliminar un chat se recuerda su ID y viaja en el sync.
  Sin eso, el dispositivo que todavía lo tenía lo devolvía y el chat reaparecía solo.
- **Un permiso por chat para consultar a la IA** (`answeringSince`): evita que el iPhone
  y el Watch pregunten lo mismo a la vez y gasten cuota doble. Es una fecha y no un
  booleano, para que venza si la app que lo tomó se cerró a mitad de camino.
- **Un archivo por conversación**: agregar un mensaje reescribe solo ese chat. Con un
  único JSON, cada pregunta reescribía el historial entero con las fotos adentro.
- **Imágenes con ImageIO** (`CGImageSourceCreateThumbnailAtIndex`): downsampling
  correcto de HEIC/HDR con orientación preservada.
- **Errores con mensajes humanos**: key inválida, rate limit del free tier, servidores
  saturados (503) — cada uno con su mensaje claro y botón de reintento.

## 🚀 Setup

1. Cloná el repo y abrí `WatchAI.xcodeproj` en Xcode 26+.
2. Conseguí una API key gratuita de Gemini en [aistudio.google.com](https://aistudio.google.com).
3. Corré la app (iPhone + Watch emparejados, simulador o dispositivo).
4. En la app: Ajustes → pegá tu API key (se guarda en el Keychain y se sincroniza
   sola al Watch).

**Smoke test de consola** (verifica el cliente de Gemini sin abrir la app):

```bash
swiftc -parse-as-library Shared/*.swift devtests/GeminiSmokeTest.swift -o /tmp/gemini_smoke
GEMINI_API_KEY="tu-key" /tmp/gemini_smoke [foto_de_prueba.png]
```

## 🗺 Roadmap

- [x] ~~Streaming de respuestas~~ (`streamGenerateContent` vía SSE, en ambas apps)
- [ ] **Claude como segundo proveedor** (`ClaudeClient: LLMClient` + switch en Settings)
- [ ] Ícono en capas con Icon Composer, para que reciba el Liquid Glass del sistema
      (los SVG ya están en `design/`; hoy se monta como PNG plano)
- [ ] Complicación de watchOS para abrir la app desde la esfera
- [ ] Renderizado LaTeX real con fracciones apiladas (SwiftMath)

## 📄 Licencia

Proyecto personal de uso educativo.
