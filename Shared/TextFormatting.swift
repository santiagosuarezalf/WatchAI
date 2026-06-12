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
        // x^{12} → x^12
        s = s.replacingOccurrences(of: #"\^\{([^{}]+)\}"#,
                                   with: "^$1", options: .regularExpression)

        // Exponentes de un dígito: x^2 → x² (solo si no siguen más dígitos)
        let superscripts = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
                            "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
        for (digit, sup) in superscripts {
            s = s.replacingOccurrences(of: #"\^"# + digit + #"(?![0-9])"#,
                                       with: sup, options: .regularExpression)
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
                let hasMathSign = line.rangeOfCharacter(from: mathSigns) != nil
                let words = line.split(separator: " ")
                let longWords = words.filter { $0.allSatisfy(\.isLetter) && $0.count >= 4 }
                return AnswerLine(id: index, text: line,
                                  isEquation: hasMathSign && longWords.isEmpty)
            }
    }
}
