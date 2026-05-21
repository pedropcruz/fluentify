import Foundation
import OllamaClient

/// Heuristic source-language classifier for the Translation Panel.
/// Pure, stateless, sub-millisecond. Returns `.pt` or `.en` only — the caller (UI)
/// derives the target language as the opposite. Default for ambiguous/empty input
/// is `.en` (pragmatic choice for tech-context users).
///
/// The heuristic is robust to Portuguese typed without accents (common when the
/// user has an English-style keyboard layout).
public struct SourceLanguageDetector: Sendable {
    public init() {}

    public func detect(_ text: String) -> Language {
        let lowercased = text.lowercased()
        let tokens = lowercased.split(whereSeparator: { !$0.isLetter })

        let ptScore =
            ptAccentScore(lowercased)
            + ptDigraphScore(lowercased)
            + ptMorphologyScore(tokens)
            + wordScore(tokens, against: Self.ptWords)

        let enScore = wordScore(tokens, against: Self.enWords)

        return ptScore > enScore ? .pt : .en
    }

    // MARK: - Heuristic components

    private func ptAccentScore(_ text: String) -> Int {
        let ptAccentChars: Set<Character> = [
            "ã", "õ", "ç",
            "á", "à", "â",
            "é", "ê",
            "í",
            "ó", "ô",
            "ú",
        ]
        var score = 0
        for char in text where ptAccentChars.contains(char) {
            score += 2
        }
        return score
    }

    /// `lh` and `nh` are common Portuguese digraphs, rare in English.
    private func ptDigraphScore(_ text: String) -> Int {
        var score = 0
        var previous: Character?
        for ch in text {
            if let prev = previous, prev == "l" || prev == "n", ch == "h" {
                score += 2
            }
            previous = ch
        }
        return score
    }

    private func wordScore<S: Sequence>(_ tokens: S, against lexicon: Set<String>) -> Int
    where S.Element == Substring {
        var score = 0
        for token in tokens where lexicon.contains(String(token)) {
            score += 1
        }
        return score
    }

    /// Suffixes that are strongly Portuguese-specific and rare in English.
    /// `-mente`: adverbs (plenamente, rapidamente). `-ção`/`-cao`/`-ções`/`-coes`:
    /// nominalisations (tradução, informacao). `-ando`/`-endo`/`-indo`: gerunds.
    private func ptMorphologyScore<S: Sequence>(_ tokens: S) -> Int
    where S.Element == Substring {
        var score = 0
        for token in tokens {
            let s = String(token)
            // Strong signals — weight 2
            if s.count > 4, s.hasSuffix("mente") { score += 2; continue }
            if s.count > 3, (s.hasSuffix("ção") || s.hasSuffix("cao")
                          || s.hasSuffix("ções") || s.hasSuffix("coes")) {
                score += 2; continue
            }
            // Moderate signal — weight 1 (gerunds also appear in some EN dialects rarely)
            if s.count > 3, (s.hasSuffix("ando") || s.hasSuffix("endo") || s.hasSuffix("indo")) {
                score += 1; continue
            }
        }
        return score
    }

    // MARK: - Lexicons

    /// Portuguese signal words. Includes accent-less variants (the user's keyboard
    /// often omits diacritics) of high-frequency verbs, pronouns, negators, etc.
    private static let ptWords: Set<String> = [
        // articles + prepositions
        "o", "a", "os", "as", "de", "da", "do", "das", "dos", "em", "para", "com",
        "por", "uma", "um", "no", "na", "nos", "nas", "ao", "aos", "à", "às",
        "pelo", "pela", "pelos", "pelas",
        // pronouns
        "eu", "tu", "ele", "ela", "nos", "nós", "voce", "você", "voces", "vocês",
        "este", "esta", "esse", "essa", "isto", "isso", "aquilo", "aquele", "aquela",
        "meu", "minha", "teu", "tua", "seu", "sua",
        // common verbs (with and without accents)
        "é", "sou", "está", "esta", "estão", "estao", "são", "sao",
        "estou", "estive", "estamos", "estiveste", "estiveram",
        "tenho", "tens", "tem", "temos", "têm", "tinha", "tive",
        "vou", "vais", "vai", "vamos", "vão", "vao", "fui", "foi",
        "posso", "podes", "pode", "podemos", "podem",
        "quero", "queres", "quer", "queremos", "querem",
        "fazer", "faço", "faz", "fazemos", "fazendo",
        "ser", "estar", "ter", "haver",
        // negation + adverbs (accent-less common)
        "não", "nao", "sim", "também", "tambem", "já", "ja", "ainda",
        "muito", "pouco", "agora", "depois", "antes", "sempre", "nunca",
        "hoje", "ontem", "amanhã", "amanha",
        // connectors
        "que", "porque", "porquê", "porque", "então", "entao", "mas", "se",
        "pois", "como", "onde", "quando", "quem", "qual",
        // greetings + frequent
        "olá", "ola", "obrigado", "obrigada", "ok", "talvez",
        // 1st person singular verbs (common in everyday text)
        "concordo", "gosto", "prefiro", "acredito", "conheço", "conheco",
        "sinto", "lembro", "recordo", "prometo", "espero", "preciso",
        "decido", "mereço", "mereco", "suponho", "agradeço", "agradeco",
        "ofereço", "ofereco", "sigo", "leio", "escrevo", "ouço", "ouco",
        // demonstratives + frequent fragments
        "disso", "destes", "destas", "deste", "desta", "nesse", "nessa",
        "neste", "nesta", "naquele", "naquela", "naqueles", "naquelas",
        // common adjectives/participles
        "concluida", "concluído", "concluido", "completo", "completa",
        "pronto", "pronta", "claro", "clara", "certo", "certa",
    ]

    /// English signal words: function-words and frequent auxiliaries.
    private static let enWords: Set<String> = [
        "the", "and", "of", "to", "in", "is", "you", "that", "it", "he", "she",
        "was", "for", "on", "are", "with", "as", "this", "but", "or", "by",
        "at", "from", "an", "be", "have", "has", "had", "will", "would",
        "could", "should", "may", "might", "must", "can",
        "my", "your", "our", "their", "his", "her", "its",
        "who", "whom", "whose", "which", "what", "when", "where", "why", "how",
        "i", "we", "they", "me", "us", "them",
        "do", "does", "did", "being", "been", "very",
    ]
}
