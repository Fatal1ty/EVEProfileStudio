import Foundation

public enum StudioLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case russian = "ru"

    public static func preferred(from identifiers: [String] = Locale.preferredLanguages) -> Self {
        identifiers.lazy
            .compactMap { $0.split(whereSeparator: { $0 == "-" || $0 == "_" }).first }
            .compactMap { Self(rawValue: $0.lowercased()) }
            .first ?? .english
    }

    public var locale: Locale { Locale(identifier: rawValue) }

    private static let russianBundle: Bundle? = {
        // The standalone app embeds the table in Contents/Resources; swift run and tests use SwiftPM.
        func table(in bundle: Bundle) -> Bundle? {
            guard let root = bundle.resourceURL else { return nil }
            return Bundle(url: root.appendingPathComponent("ru.lproj", isDirectory: true))
        }
        return table(in: Bundle.main) ?? table(in: Bundle.module)
    }()

    fileprivate func translation(for key: String) -> String {
        switch self {
        case .english: return key
        case .russian: return Self.russianBundle?.localizedString(forKey: key, value: key, table: nil) ?? key
        }
    }
}

public enum StudioLanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system, english, russian

    public var id: Self { self }

    public func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> StudioLanguage {
        switch self {
        case .system: return .preferred(from: preferredLanguages)
        case .english: return .english
        case .russian: return .russian
        }
    }
}

public struct StudioText: ExpressibleByStringLiteral, Sendable {
    private let key: String
    private let arguments: [StudioText]
    private let translatable: Bool

    public init(stringLiteral value: String) { self.init(value) }

    public init(_ key: String, _ arguments: StudioText...) {
        self.key = key
        self.arguments = arguments
        self.translatable = true
    }

    public init(_ key: String, arguments: [String]) {
        self.key = key
        self.arguments = arguments.map(Self.verbatim)
        self.translatable = true
    }

    private init(verbatim value: String) {
        key = value
        arguments = []
        translatable = false
    }

    public static func verbatim(_ value: String) -> Self { Self(verbatim: value) }

    public func translated(in language: StudioLanguage) -> String {
        guard translatable else { return key }
        let template = language.translation(for: key)
        guard !arguments.isEmpty else { return template }
        return String(format: template, locale: language.locale, arguments: arguments.map { $0.translated(in: language) as NSString })
    }
}
