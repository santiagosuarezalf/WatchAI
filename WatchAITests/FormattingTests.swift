//
//  FormattingTests.swift
//  WatchAITests
//
//  Cubre el formato de la respuesta antes de llegar a pantalla: que ninguna
//  marca de Markdown se vea cruda y que ningún signo cambie por el camino.
//

import Testing
import Foundation
@testable import WatchAI

struct FormattingTests {

    // MARK: - Clasificación de líneas

    /// El caso que se veía mal: el resultado final va en negrita y con signo
    /// de igual, así que caía en la rama de ecuaciones, que no interpretaba
    /// Markdown y dejaba los asteriscos a la vista.
    @Test func resultadoEnNegritaSigueSiendoEcuacion() {
        let lines = "**a = 3.20 m/s²**".answerLines
        #expect(lines.count == 1)
        #expect(lines[0].isEquation)
        #expect(String(lines[0].text.inlineMarkdown.characters) == "a = 3.20 m/s²")
    }

    /// Una frase con negrita no es una ecuación aunque lleve una fracción:
    /// los asteriscos ya no pueden esconder las palabras largas.
    @Test func fraseConNegritaNoEsEcuacion() {
        let lines = "**Resultado final:** 1/2".answerLines
        #expect(lines[0].isEquation == false)
        #expect(String(lines[0].text.inlineMarkdown.characters) == "Resultado final: 1/2")
    }

    @Test func ecuacionSinMarcasSigueClasificandoIgual() {
        #expect("a = 3.20 m/s²".answerLines[0].isEquation)
        #expect("El bloque baja por el plano".answerLines[0].isEquation == false)
    }

    // MARK: - Ninguna marca cruda en pantalla

    /// Recorre una respuesta entera como la que devuelve el modelo y exige
    /// que ni una sola línea llegue a pantalla con un asterisco visible.
    @Test func ningunaLineaMuestraAsteriscos() {
        let respuesta = """
        **Datos:**
        Masa (m) = 5 kg
        **Procedimiento:**
        1. **Descomposición de las fuerzas.**
        Px = m · g · sen(30°)
        El resultado final es **3.20 m/s²**
        **a = 3.20 m/s²**
        """
        for line in respuesta.answerLines {
            let visible = String(line.text.inlineMarkdown.characters)
            #expect(!visible.contains("*"), "quedó un asterisco visible en: \(visible)")
        }
    }

    /// Negrita sin cerrar: pasa mientras la respuesta llega por streaming.
    @Test func negritaSinCerrarNoDejaAsteriscos() {
        #expect(String("**Resultado parcial".inlineMarkdown.characters) == "Resultado parcial")
        #expect(String("El total es **3.20".inlineMarkdown.characters) == "El total es 3.20")
        #expect(String("*a medias".inlineMarkdown.characters) == "a medias")
    }

    @Test func negritaBienCerradaConservaElTexto() {
        #expect(String("**Resultado:** 1/2".inlineMarkdown.characters) == "Resultado: 1/2")
        #expect(String("mezcla **negrita** y *cursiva*".inlineMarkdown.characters)
                == "mezcla negrita y cursiva")
    }

    // MARK: - Los signos no se alteran

    /// Lo que el estudiante copia tiene que ser exactamente lo que resolvió
    /// el modelo: ni un símbolo cambiado ni uno perdido.
    @Test func losSignosMatematicosLleganIntactos() {
        let signos = "x² + √(9) ≠ 3 · 2 ÷ 4 ≤ π → ∞ ± 5 ≥ 2 × 3"
        #expect(String(signos.inlineMarkdown.characters) == signos)
    }

    /// Los subíndices con guion bajo son el otro caso que se veía crudo:
    /// el modelo escribe "P_x" y en pantalla aparecía el guion.
    @Test func losSubindicesSeTraducen() {
        #expect("P_x = 24.5 N".withPlainMath == "Pₓ = 24.5 N")
        #expect("v_0".withPlainMath == "v₀")
        #expect("P_{x}".withPlainMath == "Pₓ")
    }

    /// Pero un guion bajo que no es un subíndice no se toca.
    @Test func elGuionBajoQueNoEsSubindiceQuedaIgual() {
        #expect("v_total".withPlainMath == "v_total")
        #expect("snake_case".withPlainMath == "snake_case")
        #expect("_x".withPlainMath == "_x")
    }

    @Test func elLatexQueSeEscapaSeTraduce() {
        #expect("\\frac{2x}{2}".withPlainMath == "2x/2")
        #expect("\\sqrt{9}".withPlainMath == "√(9)")
        #expect("$x^2$".withPlainMath == "x²")
        #expect("x^{12}".withPlainMath == "x^12")
        #expect("a \\neq b".withPlainMath == "a ≠ b")
    }

    /// Las líneas vacías se descartan, pero el orden y el contenido del resto
    /// se mantiene tal cual.
    @Test func elTextoNoSePierdeNiSeReordena() {
        let respuesta = "Primero\n\nSegundo\n   \nTercero"
        let textos = respuesta.answerLines.map(\.text)
        #expect(textos == ["Primero", "Segundo", "Tercero"])
    }
}
