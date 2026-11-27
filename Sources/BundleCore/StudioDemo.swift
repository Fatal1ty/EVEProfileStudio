import Foundation

public enum StudioDemo {
    private struct Sample {
        let pilot: Pilot
        let portrait: String
    }

    private static let samples: [Sample] = [
        Sample(pilot: Pilot(characterID: "9000000001", accountID: "10001", name: "Character 1", accountLabel: "Account A"), portrait: "character-1.jpg"),
        Sample(pilot: Pilot(characterID: "9000000002", accountID: "10002", name: "Character 2", accountLabel: "Account B"), portrait: "character-2.jpg"),
        Sample(pilot: Pilot(characterID: "9000000003", accountID: "10002", name: "Character 3", accountLabel: "Account B"), portrait: "character-3.jpg")
    ]

    public static func portraitData(characterID: String) -> Data? {
        guard let name = samples.first(where: { $0.pilot.id == characterID })?.portrait else { return nil }
        func image(in bundle: Bundle) -> Data? {
            guard let root = bundle.resourceURL else { return nil }
            let url = root.appendingPathComponent("DemoPortraits", isDirectory: true).appendingPathComponent(name)
            return try? Data(contentsOf: url)
        }
        // The packaged app embeds this folder directly; swift run and tests use the SwiftPM bundle.
        return image(in: Bundle.main) ?? image(in: Bundle.module)
    }

    public static func seed(in store: StudioStore) throws -> Catalog {
        let folder = store.root.appendingPathComponent("Mock_tranquility/settings_Default", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let profile = try ProfileIO(url: folder)
        let pilots = samples.map(\.pilot)
        for pilot in pilots {
            try Data("demo-account-\(pilot.accountID)".utf8).write(to: folder.appendingPathComponent(SettingsKind.account.filename(id: pilot.accountID)))
            try Data("demo-character-\(pilot.id)".utf8).write(to: folder.appendingPathComponent(SettingsKind.character.filename(id: pilot.id)))
        }
        let catalog = Catalog(profilePath: profile.url.path, profileIdentity: try profile.identity(), pilots: pilots)
        try store.saveCatalog(catalog)
        try store.capture("External Display", pilot: pilots[1], from: profile, idle: {})
        try store.capture("MacBook", pilot: pilots[0], from: profile, idle: {})
        return catalog
    }
}
