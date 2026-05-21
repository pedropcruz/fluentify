import Foundation
import XCTest
@testable import FluentifyCore
import OllamaClient

final class SourceLanguageDetectorTests: XCTestCase {

    /// Plain English input without ambiguity must be detected as English.
    func test_detectsEnglish_whenInputIsPlainEnglish() {
        let detector = SourceLanguageDetector()
        XCTAssertEqual(detector.detect("Hello world"), .en)
    }

    /// Portuguese input with accented characters must be detected as PT.
    func test_detectsPortuguese_whenInputHasAccents() {
        let detector = SourceLanguageDetector()
        XCTAssertEqual(detector.detect("Olá mundo"), .pt)
    }

    /// Portuguese typed without accents (common with English keyboard layouts) must
    /// still be detected as PT via function-words and common verbs.
    func test_detectsPortuguese_whenInputHasNoAccents() {
        let detector = SourceLanguageDetector()
        XCTAssertEqual(detector.detect("estou a trabalhar"), .pt)
    }

    /// Covers the user-story range: PT-BR with accents, plain EN, ambiguous fallback,
    /// code-switching, mixed casing, and several accent-less PT shapes the user is
    /// expected to type with their English-style keyboard layout.
    func test_detect_tableDrivenCases() {
        let detector = SourceLanguageDetector()

        let cases: [(input: String, expected: Language, why: String)] = [
            // EN unambiguous
            ("The quick brown fox jumps over the lazy dog", .en, "EN function-words dominate"),
            ("I am going home", .en, "EN pronouns/auxiliaries"),

            // PT with accents (canonical)
            ("Estou a ir para casa de autocarro", .pt, "PT function-words + verb"),
            ("Você está fazendo o quê?", .pt, "PT-BR detected as PT (we don't distinguish on detection)"),

            // PT without accents (the user's English-keyboard reality)
            ("ola mundo", .pt, "PT greeting without acute"),
            ("voce pode confirmar isto?", .pt, "PT pronoun + verb + demonstrative, all accent-less"),
            ("nao sei se vou", .pt, "PT negator + verb, accent-less"),
            ("ja podes ver o resultado", .pt, "PT adverb + verb + article, accent-less"),
            ("trabalho em casa", .pt, "PT digraph `lh` carries the signal"),

            // Empty / ambiguous → default EN
            ("", .en, "empty input falls back to EN"),
            ("Hi", .en, "single short word, no signal"),
            ("...!", .en, "punctuation only falls back to EN"),

            // Code-switching: PT signal wins when present
            ("OK então let's go", .pt, "Portuguese `então` (ã) outweighs surrounding EN tokens"),

            // Morphological signals (regression cases discovered during T7 smoke test)
            ("Concordo plenamente!", .pt, "`plenamente` ends in PT -mente suffix"),
            ("rapidamente, facilmente, completamente", .pt, "stacked -mente adverbs"),
            ("a tradução está pronta", .pt, "`tradução` (-ção) + accents"),
            ("operacao concluida", .pt, "`operacao` (-cao without accent) is still PT"),
            ("Estavam a fazendo o trabalho", .pt, "gerund -endo + verb + article + lh"),
            ("concordo, gosto disso", .pt, "common 1st person verbs (concordo, gosto)"),
        ]

        for c in cases {
            XCTAssertEqual(
                detector.detect(c.input), c.expected,
                "Input: \"\(c.input)\" — \(c.why)"
            )
        }
    }
}
