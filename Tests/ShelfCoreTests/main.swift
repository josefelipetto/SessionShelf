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
    try testLoginItem()
    try testShelf()
    try testFolderRules()
    try testShelfPosition()
    try testTerminalLocator()
    try testDesktopLocator()
    try testTitles()
    try testClaudeReader()
    try testCodexReader()
    print("OK · Fila, armazenamento, início automático, links e leitores locais")
} catch {
    fputs("FALHA · \(error)\n", stderr)
    exit(1)
}
