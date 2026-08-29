//
//  TextFormatting.swift
//  WatchAI
//
//  Limpieza del texto que devuelve la IA antes de mostrarlo en pantalla.
//  Aunque el system prompt prohíbe LaTeX, a veces al modelo se le escapa;
//  acá traducimos lo más común a símbolos Unicode legibles.
//

import Foundation

extension String {
    /// Convierte notación LaTeX a texto plano legible: \frac{a}{b} → a/b,
    /// \sqrt{x} → √(x), x^2 → x², y quita delimitadores como $$.
    var withPlainMath: String {
        var s = self

        // Comandos con argumentos entre llaves
        s = s.replacingOccurrences(of: #"\\frac\{([^{}]+)\}\{([^{}]+)\}"#,
                                   with: "$1/$2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\sqrt\{([^{}]+)\}"#,
                                   with: "√($1)", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\boxed\{([^{}]+)\}"#,
                                   with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\text\{([^{}]+)\}"#,
                                   with: "$1", options: .regularExpression)
        // x^{12} → x^12,  P_{x} → P_x
        s = s.replacingOccurrences(of: #"\^\{([^{}]+)\}"#,
                                   with: "^$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"_\{([^{}]+)\}"#,
                                   with: "_$1", options: .regularExpression)

        // Exponentes de un dígito: x^2 → x² (solo si no siguen más dígitos)
        let superscripts = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
                            "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
        for (digit, sup) in superscripts {
            s = s.replacingOccurrences(of: #"\^"# + digit + #"(?![0-9])"#,
                                       with: sup, options: .regularExpression)
        }

        // Subíndices de un carácter: P_x → Pₓ, v_0 → v₀. Solo se traducen los
        // que tienen glifo Unicode propio; para el resto está la regla del
        // system prompt, que pide no usar guion bajo.
        let subscripts = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
                          "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
                          "a": "ₐ", "e": "ₑ", "h": "ₕ", "i": "ᵢ", "j": "ⱼ",
                          "k": "ₖ", "l": "ₗ", "m": "ₘ", "n": "ₙ", "o": "ₒ",
                          "p": "ₚ", "r": "ᵣ", "s": "ₛ", "t": "ₜ", "u": "ᵤ",
                          "v": "ᵥ", "x": "ₓ"]
        for (plain, sub) in subscripts {
            // Solo si cuelga de un símbolo y no arrastra más caracteres detrás:
            // así "snake_case" o "v_total" quedan intactos.
            s = s.replacingOccurrences(of: #"(?<=[A-Za-z0-9])_"# + plain + #"(?![A-Za-z0-9])"#,
                                       with: sub, options: .regularExpression)
        }

        // Símbolos sueltos. OJO: los largos van primero (\leq antes que \le)
        let symbols: [(String, String)] = [
            ("\\cdot", "·"), ("\\times", "×"), ("\\div", "÷"),
            ("\\leq", "≤"), ("\\geq", "≥"), ("\\neq", "≠"),
            ("\\le", "≤"), ("\\ge", "≥"), ("\\ne", "≠"),
            ("\\pm", "±"), ("\\infty", "∞"), ("\\pi", "π"),
            ("\\rightarrow", "→"), ("\\to", "→"), ("\\approx", "≈"),
        ]
        for (latex, plain) in symbols {
            s = s.replacingOccurrences(of: latex, with: plain)
        }

        // Delimitadores que envuelven las fórmulas
        for delimiter in ["$$", "$", "\\(", "\\)", "\\[", "\\]"] {
            s = s.replacingOccurrences(of: delimiter, with: "")
        }
        return s
    }
}

extension String {
    /// El texto tal como se va a ver, sin las marcas de Markdown. Se usa para
    /// clasificar, nunca para mostrar: con los asteriscos puestos, un resultado
    /// como "**a = 3.20 m/s²**" parece una ecuación pura porque las marcas
    /// parten las palabras y la heurística ya no encuentra ninguna larga.
    var withoutEmphasisMarkers: String {
        replacingOccurrences(of: "*", with: "")
    }

    /// La línea sin las marcas de énfasis que quedaron sin pareja. Pasa mientras
    /// la respuesta llega por streaming (la negrita ya abrió pero todavía no
    /// cierra) y si el modelo parte una negrita en dos líneas: sin esto el
    /// asterisco se vería crudo en pantalla.
    var withBalancedEmphasis: String {
        var out: [Character] = []
        var boldStart: Int?   = nil   // dónde abrió un ** que sigue sin cerrar
        var italicStart: Int? = nil   // ídem para un * suelto
        let chars = Array(self)
        var index = 0

        while index < chars.count {
            guard chars[index] == "*" else {
                out.append(chars[index])
                index += 1
                continue
            }
            if index + 1 < chars.count && chars[index + 1] == "*" {
                boldStart = (boldStart == nil) ? out.count : nil
                out.append(contentsOf: "**")
                index += 2
            } else {
                italicStart = (italicStart == nil) ? out.count : nil
                out.append("*")
                index += 1
            }
        }

        // Lo que quedó abierto se borra. De atrás hacia adelante, para que
        // sacar una marca no corra el índice de la otra.
        for start in [boldStart, italicStart].compactMap({ $0 }).sorted(by: >) {
            out.removeSubrange(start ..< start + (start == boldStart ? 2 : 1))
        }
        return String(out)
    }

    /// Interpreta el Markdown que la app soporta dentro de una línea
    /// (**negrita**, *cursiva*) y devuelve el texto ya listo para mostrar.
    /// Es el único camino de salida a pantalla: así ninguna vista puede
    /// olvidarse de interpretarlo y dejar los asteriscos a la vista.
    var inlineMarkdown: AttributedString {
        let source = withBalancedEmphasis
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: source, options: options))
            ?? AttributedString(source)
    }
}

// Una línea de la respuesta, ya clasificada: ¿es una ecuación o texto normal?
// Las ecuaciones se muestran centradas y con fuente de fórmula, como en un libro.
struct AnswerLine: Identifiable {
    let id: Int
    let text: String
    let isEquation: Bool
}

extension String {
    /// Separa la respuesta en líneas y marca cuáles son ecuaciones puras.
    /// Heurística: tiene signos matemáticos y NO tiene palabras largas (≥4 letras).
    var answerLines: [AnswerLine] {
        let mathSigns = CharacterSet(charactersIn: "=≠≤≥≈+−×·÷√→^/⁰¹²³⁴⁵⁶⁷⁸⁹")
        return withPlainMath
            .components(separatedBy: "\n")
            .enumerated()
            .compactMap { index, raw in
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty { return nil }
                // Se clasifica sobre el texto visible: los asteriscos de la
                // negrita no deben decidir si una línea es una ecuación.
                let visible = line.withoutEmphasisMarkers
                let hasMathSign = visible.rangeOfCharacter(from: mathSigns) != nil
                let words = visible.split(separator: " ")
                let longWords = words.filter { $0.allSatisfy(\.isLetter) && $0.count >= 4 }
                return AnswerLine(id: index, text: line,
                                  isEquation: hasMathSign && longWords.isEmpty)
            }
    }
}
