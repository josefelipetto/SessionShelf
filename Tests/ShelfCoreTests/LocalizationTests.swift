import Foundation
import ShelfCore

func testLocalization() throws {
    let previous = Localization.language
    defer { Localization.language = previous }
    try check(AppLanguage.system.resolved(preferred: ["fr-CA", "pt-BR", "en-US"]) == .pt,
              "Idioma • primeira preferência compatível")
    try check(AppLanguage.system.resolved(preferred: ["en-BR", "pt"]) == .en,
              "Idioma • país não substitui idioma")
    try check(AppLanguage.system.resolved(preferred: ["ES_419", "pt-PT"]) == .es,
              "Idioma • locale com região numérica e separador alternativo")
    try check(AppLanguage.system.resolved(preferred: ["ja-JP", "de"]) == .en
              && AppLanguage.system.resolved(preferred: []) == .en, "Idioma • fallback para inglês")
    try check(AppLanguage.pt.resolved(preferred: ["es"]) == .pt, "Idioma • opção manual tem precedência")
    try check([AppLanguage.pt, .en, .es].map(\.displayName) == ["Português", "English", "Español"],
              "Idioma • cada idioma mantém seu nome nativo")

    Localization.language = .en
    try check(AppLanguage.system.displayName == "Use system language" && L("%d pendentes", 7) == "7 pending",
              "Idioma • catálogo inglês e formato numérico")
    Localization.language = .es
    try check(AppLanguage.system.displayName == "Usar el idioma del sistema" && L("Processando") == "En curso",
              "Idioma • troca imediata para espanhol")
    try check(L("Falha na leitura de %@", "Codex") == "No se pudieron leer los datos de Codex",
              "Idioma • formato de texto")
    Localization.language = .pt
    try check(L("Processando") == "Processando" && L("%d pendentes", 3) == "3 pendentes",
              "Idioma • volta ao português")
    Localization.language = .system
    let automatic = L("Processando")
    Localization.language = AppLanguage.system.resolved()
    try check(automatic == L("Processando"), "Idioma • seguir as preferências atuais do macOS")
    try check(L("Sem tradução 100%") == "Sem tradução 100%" && L("%@ de %d", "A", 5) == "A de 5",
              "Idioma • chave ausente preserva a frase original e os argumentos")

    // Check every packaged translation against the source tables, including
    // keys whose Portuguese fallback could otherwise hide a missing resource.
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/ShelfCore/Resources")
    var portugueseKeys = Set<String>()
    for language in [AppLanguage.pt, .en, .es] {
        Localization.language = language
        let url = root.appendingPathComponent(language.rawValue + ".lproj/Localizable.strings")
        let object = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let entries = object as? [String: String] ?? [:]
        if language == .pt { portugueseKeys = Set(entries.keys) }
        try check(!entries.isEmpty && Set(entries.keys) == portugueseKeys,
                  "Idioma • chaves de catálogo ausentes ou extras em \(language.rawValue)")
        for (key, value) in entries {
            try check(!value.isEmpty && L(key) == value, "Idioma • tradução incorreta em \(language.rawValue) para \(key)")
            let placeholders = { (text: String) in text.matches(of: #/%[@d]/#).map { String($0.output) } }
            try check(placeholders(key) == placeholders(value),
                      "Idioma • formato divergente em \(language.rawValue) para \(key)")
        }
    }
}
