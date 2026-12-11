import Foundation
import os

public enum AppLanguage: String, CaseIterable, Sendable {
    case system, pt, en, es

    public func resolved(preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard self == .system else { return self }
        for identifier in preferred {
            let code = identifier.prefix { $0 != "-" && $0 != "_" }.lowercased()
            if let language = AppLanguage(rawValue: code), language != .system { return language }
        }
        return .en
    }

    public var displayName: String {
        switch self {
        case .system: return L("Seguir o sistema")
        case .pt: return "Português"
        case .en: return "English"
        case .es: return "Español"
        }
    }
}

public enum Localization {
    private static let selection = OSAllocatedUnfairLock(initialState: AppLanguage.system)

    public static var language: AppLanguage {
        get { selection.withLock { $0 } }
        set { selection.withLock { $0 = newValue } }
    }

    // SwiftPM's Bundle.module accessor can trap if its development bundle is
    // missing. The installed .app ships its catalogs directly in Resources.
    private static var resourceRoot: URL? {
        if Bundle.main.bundleURL.pathExtension == "app" { return Bundle.main.resourceURL }
        #if SWIFT_PACKAGE
        return Bundle.module.resourceURL
        #else
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources")
        #endif
    }

    fileprivate static let catalogs: [AppLanguage: [String: String]] = {
        guard let root = resourceRoot else { return [:] }
        var result = [AppLanguage: [String: String]]()
        for language in AppLanguage.allCases where language != .system {
            // Resolve the exact table rather than allowing Bundle to choose a
            // different language based on the user's system preferences.
            let file = root.appendingPathComponent(language.rawValue + ".lproj/Localizable.strings")
            guard let data = try? Data(contentsOf: file),
                  let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
            else { continue }
            result[language] = table
        }
        return result
    }()
}

public func L(_ key: String, _ args: CVarArg...) -> String {
    let choice = Localization.language
    let language = choice == .system ? choice.resolved() : choice
    let format = Localization.catalogs[language]?[key] ?? key
    guard !args.isEmpty else { return format }
    return String(format: format, locale: Locale(identifier: language.rawValue), arguments: args)
}
