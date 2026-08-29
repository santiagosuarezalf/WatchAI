# Pendientes de WatchAI

Backlog abierto el **29 de agosto de 2026**, después de un día de uso real de la app
resolviendo ejercicios. No son ideas: son las fricciones que aparecieron usándola.

El hilo común de los tres primeros: **la app hoy sirve para leer una respuesta, pero
lo que hace falta es copiarla al cuaderno**. Son dos objetivos distintos y el diseño
actual está optimizado para el primero.

---

## Referencias visuales

Las capturas que originaron este backlog están **fuera del repo a propósito** (es
público y son trabajos de clase). Viven en la carpeta de memoria del proyecto:

    ~/.claude/projects/-Users-santiagosuarez-Proyectos-WatchAI/memory/capturas/

| Archivo | Qué muestra |
|---|---|
| `claude-fraccion-limite-infinito.png` | **El objetivo.** Claude resolviendo `P(t) = 120t/(300+3t)`: la fracción armada de verdad con numerador arriba y denominador abajo, el `lim` con su `t → ∞` debajo, y el resultado `40` en un recuadro. |
| `claude-limite-trigonometrico.png` | **El objetivo, caso difícil.** `sen(7t)/sen(2t)`: fracciones anidadas —una fracción dentro de otra— que en una sola línea serían ilegibles. El resultado `7/2` en recuadro, apilado. |
| `watchai-formato-plano-actual.png` | **De dónde partimos.** WatchAI hoy: todo en línea (`1 / (√(h + 4) + 2)`), mucho texto que no se copia al cuaderno, y el `---` crudo del punto 4. |

Conviene **abrirlas antes de proponer un plan** para el punto 1 o el 3: la diferencia
entre una fracción apilada y una en línea se entiende mirándola, no leyéndola descrita.

---

## 1. Fórmulas en dos dimensiones (como las muestra Claude)

*(Ver `claude-fraccion-limite-infinito.png` y `claude-limite-trigonometrico.png`
contra `watchai-formato-plano-actual.png`.)*

**Qué pasa.** Todo sale en una sola línea: `1 / (√(h + 4) + 2)`. Claude muestra la
fracción real, con el numerador arriba y el denominador abajo, el `lim` con su
`h → 0` debajo, y el resultado final en un recuadro. A la hora de copiar al cuaderno
la diferencia es enorme: en una línea hay que reconstruir mentalmente la estructura.

**Ojo: esto invierte una decisión de diseño ya tomada.** Hoy el proyecto hace lo
contrario a propósito:

- `SystemPrompt.swift` le **prohíbe** al modelo usar LaTeX.
- `TextFormatting.withPlainMath` **borra** el LaTeX que se escapa.
- El README lo vende como funcionalidad: *"Matemáticas legibles sin LaTeX"*.

Para renderizar como Claude hay que ir al revés: **pedirle LaTeX al modelo y
renderizarlo**. No es un ajuste de formato, es cambiar el enfoque. Vale la pena, pero
conviene entrar sabiéndolo.

**Restricción dura, verificada compilando (no con grep):**

> **WebKit no existe en watchOS.** `import WebKit` compila en iOS y falla en watchOS
> con `no such module 'WebKit'`.

Eso **descarta el camino fácil**: KaTeX o MathJax dentro de un `WKWebView`, que sería
media hora de trabajo en el iPhone, es imposible en el reloj. Y el reloj es
justamente donde más importa.

**Opciones:**

| | Enfoque | A favor | En contra |
|---|---|---|---|
| **A** | SwiftMath (paquete SPM, port de iosMath en Swift puro sobre CoreText) | Poco trabajo, calidad tipográfica probada | Hay que **verificar si soporta watchOS**; rompe el "sin dependencias externas" del README |
| **B** | KaTeX en WKWebView (iPhone) + otra cosa en el reloj | Óptimo en el iPhone | **Dos renderers distintos**: el doble de mantenimiento y las dos apps se ven distinto |
| **C** | Renderer propio en SwiftUI para el subconjunto que se usa | Funciona en ambas, cero dependencias, control total | El más trabajo |

**Recomendación a discutir:** la **C** es probablemente la correcta. El subconjunto que
realmente aparece en estos ejercicios es chico y acotado: fracción, raíz, exponente,
subíndice, límite con su tendencia debajo, y recuadro del resultado. Con `VStack` +
`GeometryReader` y alineación por línea base se cubre casi todo, y es lo único que da
el mismo resultado en el iPhone y en el reloj.

**Decisión que hay que tomar antes de empezar:** ¿se acepta una dependencia externa?
Eso define A contra C. La respuesta cambia todo el plan.

**Archivos:** `Shared/SystemPrompt.swift`, `Shared/TextFormatting.swift`,
`WatchAI/ChatView.swift`, `WatchAI Watch App/ChatDetailView.swift`.

**Cuidado al migrar:** los chats viejos están guardados como texto plano. El renderer
nuevo no puede romperlos. Hay que decidir si se re-renderizan o quedan como están.

---

## 2. Que diga solo lo que hay que escribir

**Qué pasa.** La respuesta trae mucho texto que no se anota: *"Evaluamos directamente
el límite:"*, *"Es una indeterminación."*, *"Aplicamos diferencia de cuadrados"*. Para
copiar al cuaderno sobra. Lo que se necesita es:

1. El enunciado que leyó (para confirmar que entendió bien el ejercicio).
2. Los pasos **tal cual se escriben**, nada más.
3. El `R/: ...` final.

No es "dame solo la respuesta": el paso a paso sigue haciendo falta. Es **el paso a
paso que se anota**, sin el que sirve para entenderlo.

**Ojo: contradice el prompt actual.** Hoy `SystemPrompt` pide explícitamente
*"justificando cada paso (qué regla o propiedad usaste)"*. Hay que sacarlo o meterlo
detrás de un interruptor.

**Decisión pendiente:** ¿reemplaza al estilo actual o convive como opción?

- Si **reemplaza**: más simple, un solo prompt, pero se pierde el modo "entender",
  que sirve cuando el tema es nuevo.
- Si **convive**: un interruptor en Ajustes (¿"Modo transcripción"?), quizá también
  por chat. Más flexible, más superficie que mantener.

Por cómo apareció la necesidad ("para lo que sirve esta app"), suena a que el modo
transcripción debería ser **el que viene por defecto**.

**Conservar sí o sí:** la regla de transcribir lo que se leyó en la foto. Es lo que
permite darse cuenta de que el modelo leyó mal antes de copiar media hoja equivocada.

**Archivos:** `Shared/SystemPrompt.swift`, `WatchAI/SettingsView.swift`,
`WatchAI Watch App/WatchSettingsView.swift`.

---

## 3. El reloj: un lienzo en vez de paredes

**Qué pasa.** En el reloj las fórmulas largas y los pasos largos se cortan y saltan de
renglón, así que se pierde el hilo. Hoy el contenido está encajonado en el ancho de la
pantalla: `ChatDetailView.swift:29` usa un `ScrollView` **solo vertical**, y las
burbujas se ajustan al ancho disponible.

**La idea:** que el chat se sienta un tablero por el que uno se mueve arrastrando
también hacia los costados, en vez de una columna angosta con paredes a los lados.

**Por dónde va:**

- `ScrollView([.horizontal, .vertical])` como contenedor.
- `.fixedSize(horizontal: true, vertical: false)` en las líneas de ecuación, para que
  **no se corten** y se extiendan a lo ancho todo lo que necesiten.

**Trampa que hay que probar en el reloj de verdad, no en el simulador:** en watchOS la
corona maneja el scroll vertical, y **el arrastre horizontal compite con el gesto del
sistema de deslizar desde el borde izquierdo para volver atrás**. Si se comen ese
gesto, navegar se vuelve incómodo. Verificar temprano: puede condicionar todo el
enfoque.

**Alternativa que vale evaluar antes de construir el lienzo:** un **modo paso a paso**,
un paso por pantalla, avanzando con la corona. Para copiar mirando la muñeca puede
funcionar mejor que un lienzo: no hay que buscar dónde quedó uno, y cada paso entra
completo sin cortarse. Quizá convenga probar esto primero, que es más barato.

**Archivos:** `WatchAI Watch App/ChatDetailView.swift` (el `ScrollView` y `WatchBubble`).

---

## 4. Bug vivo: el `---` se ve crudo en pantalla

**Chico y confirmado**, buen arranque para la próxima sesión.

**Evidencia:** en `watchai-formato-plano-actual.png`, del chat del 28/8 a las 8:13 PM,
se ve una línea `---`
suelta entre el enunciado y la resolución. Ese chat es **posterior** al arreglo de
formato instalado a las 7:56 PM.

**Causa, verificada en código:** anoche se agregó al system prompt la regla de no usar
`---`, y **el modelo la escribió igual**. Como `---` no tiene signos matemáticos, cae
en la rama de texto y se imprime tal cual.

**Conclusión que importa más que el bug:** las reglas del system prompt son
**sugerencias, no garantías**. Todo lo que no debe verse en pantalla hay que
manejarlo también en el renderer. Conviene revisar con esa mirada las demás reglas de
formato que hoy dependen solo del prompt.

**Arreglo:** en `String.answerLines` (`Shared/TextFormatting.swift`), descartar las
líneas que sean solo guiones, o convertirlas en un separador visual de verdad.

**Prueba a agregar:** un caso en `WatchAITests/FormattingTests.swift` que verifique
que una línea `---` no llega a pantalla.

---

## Orden sugerido

1. **El `---`** (#4) — chico, cierra algo que ya está roto.
2. **El prompt de transcripción** (#2) — es el de mejor relación valor/esfuerzo: solo
   texto, sin tocar arquitectura, y cambia de raíz para qué sirve la app.
3. **El reloj** (#3) — probar primero el modo paso a paso, que es más barato que el
   lienzo, y medir cuál se siente mejor.
4. **Las fórmulas en 2D** (#1) — el más grande. Va último porque conviene entrar
   sabiendo ya lo que se aprendió en los otros tres, sobre todo en el del reloj.

**Antes de arrancar el #1 hay que decidir:** ¿se acepta una dependencia externa?
