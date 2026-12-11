import Foundation
import ShelfCore

struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw CheckFailure(description: message) }
}

do {
    try testLocalization()
    try testShelf()
    try testShelfPosition()
    try testTitles()
    try testClaudeReader()
    try testCodexReader()
    print("OK · Fila, armazenamento, links e leitores locais")
} catch {
    fputs("FALHA · \(error)\n", stderr)
    exit(1)
}
