import Foundation
import OllamaClient

// Reads model name from CLI arg or defaults to tower-plus-9b.
// Usage: swift run PromptLab [model]
let model = CommandLine.arguments.dropFirst().first ?? "tower-plus-9b"

struct Snippet {
    let direction: String
    let input: String
    let source: Language
    let target: Language
}

let snippets: [Snippet] = [
    .init(direction: "EN→PT", input: "Hey, can you ping me when you're done?",
          source: .en, target: .pt),
    .init(direction: "EN→PT", input: "We're freezing all non-critical merges after Thursday.",
          source: .en, target: .pt),
    .init(direction: "EN→PT", input: "I'll grab a coffee, want anything?",
          source: .en, target: .pt),
    .init(direction: "PT→EN", input: "Estou a ir para casa de autocarro.",
          source: .pt, target: .en),
    .init(direction: "PT→EN", input: "Podes confirmar o pedido de merge antes do almoço?",
          source: .pt, target: .en),
]

let client = OllamaClient(model: model)

print("=== PromptLab — model: \(model) ===\n")
fflush(stdout)

for snippet in snippets {
    print("── \(snippet.direction)")
    print("IN:  \(snippet.input)")
    print("OUT: ", terminator: "")
    fflush(stdout)

    let start = Date()
    var firstTokenAt: TimeInterval?
    var fullOutput = ""
    do {
        for try await delta in client.translate(
            input: snippet.input,
            sourceLanguage: snippet.source,
            targetLanguage: snippet.target
        ) {
            if firstTokenAt == nil {
                firstTokenAt = Date().timeIntervalSince(start)
            }
            print(delta, terminator: "")
            fflush(stdout)
            fullOutput += delta
        }
        let total = Date().timeIntervalSince(start)
        let firstMs = Int((firstTokenAt ?? total) * 1000)
        let totalMs = Int(total * 1000)
        print("\n(first token: \(firstMs)ms, total: \(totalMs)ms)")
    } catch {
        print("\nERR: \(error)")
    }
    print("")
    fflush(stdout)
}
