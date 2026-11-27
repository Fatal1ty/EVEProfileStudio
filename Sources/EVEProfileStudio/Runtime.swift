import AppKit
import BundleCore
import Foundation
import SwiftUI

enum GameStatus: Equatable {
    case idle, running, unknown

    @MainActor static func detect() -> Self {
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier?.lowercased(),
               (id.hasPrefix("com.ccpgames") || id.hasPrefix("com.ccp.")),
               id.contains("eve") {
                return .running
            }
            if let url = app.executableURL, isEVEProcess(url.path) { return .running }
            if let name = app.localizedName, isEVEProcess(name) { return .running }
        }
        // Covers clients without a Dock icon, plus launchers using a different bundle ID.
        let ps = Process()
        let output = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-axww", "-o", "comm="]
        ps.standardOutput = output
        ps.standardError = FileHandle.nullDevice
        do {
            try ps.run()
            let bytes = output.fileHandleForReading.readDataToEndOfFile()
            ps.waitUntilExit()
            guard ps.terminationStatus == 0, let text = String(data: bytes, encoding: .utf8), !text.isEmpty else { return .unknown }
            return text.split(separator: "\n").contains { isEVEProcess(String($0)) } ? .running : .idle
        } catch {
            return .unknown
        }
    }

    static func isEVEProcess(_ value: String) -> Bool {
        let path = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let leaf = path.split(separator: "/").last.map(String.init) ?? path
        let names: Set<String> = ["eve", "eve online", "eve-online", "eveonline", "eve launcher", "eve online launcher", "eve-launcher", "evelauncher", "exefile", "exefile.exe"]
        return names.contains(leaf) || leaf.hasPrefix("eve-online helper") ||
            ["/eve.app/contents/", "/eve launcher.app/contents/", "/eve online.app/contents/", "/eve-online.app/contents/"].contains { path.contains($0) }
    }

    func requireIdle() throws {
        switch self {
        case .idle: break
        case .running: throw StudioError.unavailable("Quit all EVE clients normally, then quit the launcher with ⌘Q.")
        case .unknown: throw StudioError.unavailable("Could not check EVE processes. Writing is disabled.")
        }
    }
}

struct EVECharacterService {
    private struct Identity: Decodable { let name: String }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpAdditionalHeaders = ["User-Agent": "EVEProfileStudio/0.1 (macOS character metadata)"]
        return URLSession(configuration: config)
    }()

    static func name(id: String) async -> String? {
        guard SettingsKind.isValidID(id),
              let url = URL(string: "https://esi.evetech.net/characters/\(id)/"),
              let bytes = await fetch(url, maxBytes: 256_000) else { return nil }
        return try? JSONDecoder().decode(Identity.self, from: bytes).name
    }

    @MainActor static func portrait(id: String, cache: URL) async -> Data? {
        guard SettingsKind.isValidID(id) else { return nil }
        let file = cache.appendingPathComponent("\(id).jpg")
        if let data = try? Data(contentsOf: file), data.count < 512_000, NSImage(data: data) != nil { return data }
        guard let url = URL(string: "https://images.evetech.net/characters/\(id)/portrait?size=128"),
              let data = await fetch(url, maxBytes: 512_000),
              NSImage(data: data) != nil else { return nil }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }

    private static func fetch(_ url: URL, maxBytes: Int) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              !data.isEmpty, data.count <= maxBytes else { return nil }
        return data
    }
}

enum Route: Hashable {
    case library, pilot(String), history
}

enum Panel: Identifiable {
    case register, capture(String?), apply(UUID, String?), restore(UUID)
    var id: String {
        switch self {
        case .register: return "register"
        case .capture(let id): return "capture-\(id ?? "")"
        case .apply(let id, let target): return "apply-\(id.uuidString)-\(target ?? "")"
        case .restore(let id): return "restore-\(id.uuidString)"
        }
    }
}

@MainActor
final class StudioModel: ObservableObject {
    @Published var route: Route? = .library
    @Published var panel: Panel?
    @Published var status: GameStatus = .unknown
    @Published var catalog = Catalog()
    @Published var bundles: [BundleSnapshot] = []
    @Published var history: [ProfileOperation] = []
    @Published var toast: StudioText?
    @Published var error: StudioText?
    @Published var pending = false
    @Published var languagePreference: StudioLanguagePreference {
        didSet { UserDefaults.standard.set(languagePreference.rawValue, forKey: Self.languageKey) }
    }

    private static let languageKey = "StudioLanguagePreference"
    let demo: Bool
    let appRoot: URL
    var portraitCache: URL { appRoot.appendingPathComponent("Portraits", isDirectory: true) }
    private var store: StudioStore?

    init() {
        languagePreference = UserDefaults.standard.string(forKey: Self.languageKey)
            .flatMap(StudioLanguagePreference.init(rawValue:)) ?? .system
        let isDemo = ProcessInfo.processInfo.arguments.contains("--demo")
        demo = isDemo
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        appRoot = isDemo ? FileManager.default.temporaryDirectory.appendingPathComponent("EVEProfileStudio-demo-\(UUID().uuidString)", isDirectory: true)
                         : support.appendingPathComponent("EVE Profile Studio", isDirectory: true)
        do {
            let store = try StudioStore(root: appRoot)
            self.store = store
            catalog = try store.catalog()
            if demo {
                try createDemo()
            } else if catalog.profilePath == nil {
                let ccp = support.appendingPathComponent("CCP/EVE", isDirectory: true)
                let candidates = ProfileIO.discover(in: ccp)
                if candidates.count == 1 { try updateProfile(candidates[0]) }
            }
            try refresh()
            refreshStatus()
        } catch { self.error = StudioError.message(for: error) }
    }

    var language: StudioLanguage { languagePreference.resolve() }

    func text(_ value: StudioText) -> String { value.translated(in: language) }
    func t(_ key: String, _ arguments: String...) -> String { text(StudioText(key, arguments: arguments)) }
    func pilotName(_ pilot: Pilot) -> String { text(pilot.nameText) }
    func accountName(_ pilot: Pilot) -> String { text(pilot.accountText) }
    func date(_ value: Date) -> String { value.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: language.locale)) }

    var profileReady: Bool {
        guard let path = catalog.profilePath, let profile = try? ProfileIO(url: URL(fileURLWithPath: path)) else { return false }
        return (try? profile.identity()) == catalog.profileIdentity && catalog.profileIdentity != nil
    }

    var canWrite: Bool { status == .idle && profileReady && !pending }

    var pilots: [Pilot] { catalog.pilots.sorted { pilotName($0).localizedStandardCompare(pilotName($1)) == .orderedAscending } }

    var accountGroups: [[Pilot]] {
        Dictionary(grouping: pilots, by: \.accountID).values
            .sorted { ($0.first.map(accountName) ?? "").localizedStandardCompare($1.first.map(accountName) ?? "") == .orderedAscending }
    }

    func pilot(_ id: String) -> Pilot? { catalog.pilots.first { $0.id == id } }
    func bundle(_ id: UUID) -> BundleSnapshot? { bundles.first { $0.id == id } }
    func operation(_ id: UUID) -> ProfileOperation? { history.first { $0.id == id } }
    func siblings(of pilot: Pilot) -> [Pilot] { pilots.filter { $0.accountID == pilot.accountID && $0.id != pilot.id } }

    func refreshStatus() { status = demo ? .idle : GameStatus.detect() }

    func requireIdle() throws {
        refreshStatus()
        try status.requireIdle()
    }

    func chooseProfile() {
        guard !demo else { return }
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.canCreateDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CCP/EVE")
        dialog.prompt = t("Connect")
        dialog.message = t("Choose the settings_Default folder for Tranquility.")
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let profile = try ProfileIO(url: url)
            let identity = try profile.identity()
            if !catalog.pilots.isEmpty && (catalog.profilePath != profile.url.path || catalog.profileIdentity != identity) {
                let alert = NSAlert()
                alert.messageText = t("Connect a different Default folder?")
                alert.informativeText = t("Bundles and history will be kept. You will need to link your pilots to the new folder.")
                alert.addButton(withTitle: t("Connect"))
                alert.addButton(withTitle: t("Cancel"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try updateProfile(url)
            toast = "Default folder connected."
        } catch { self.error = StudioError.message(for: error) }
    }

    func scan() throws -> ProfileScan {
        try requireIdle()
        let result = try profile().scan()
        try requireIdle()
        return result
    }

    func bind(characterID: String, accountID: String, name: String, accountLabel: String) throws {
        guard !pending else { throw StudioError.conflict("Recover the interrupted operation first.") }
        let files = try scan()
        guard files.characters[characterID] != nil, files.accounts[accountID] != nil else {
            throw StudioError.invalid("The selected files are no longer in Default.")
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = accountLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let sameAccount = catalog.pilots.first { $0.accountID == accountID }
        let previous = pilot(characterID)
        var updated = catalog
        updated.pilots.removeAll { $0.id == characterID }
        let pilot = Pilot(characterID: characterID, accountID: accountID,
                          name: cleanName.isEmpty ? previous?.name ?? "" : cleanName,
                          accountLabel: label.isEmpty ? sameAccount?.accountLabel ?? "" : label)
        if !label.isEmpty {
            for index in updated.pilots.indices where updated.pilots[index].accountID == accountID {
                updated.pilots[index].accountLabel = label
            }
        }
        updated.pilots.append(pilot)
        try useStore().saveCatalog(updated)
        catalog = updated
        route = .pilot(pilot.id)
        toast = "Pilot linked to Default."
    }

    func capture(_ name: String, pilot: Pilot) throws {
        let bundle = try useStore().capture(name, pilot: pilot, from: profile(), idle: requireIdle)
        try refresh()
        route = .library
        toast = StudioText("Saved bundle “%@”.", .verbatim(bundle.name))
    }

    func apply(_ bundle: BundleSnapshot, to target: Pilot) throws {
        defer { pending = store?.hasPendingOperation ?? false }
        _ = try useStore().apply(bundle, to: target, in: profile(), idle: requireIdle)
        try refresh()
        route = .pilot(target.id)
        toast = StudioText("Applied “%@” to Default for %@.", .verbatim(bundle.name), target.nameText)
    }

    func restore(_ entry: ProfileOperation) throws {
        defer { pending = store?.hasPendingOperation ?? false }
        _ = try useStore().restore(entry, in: profile(), idle: requireIdle)
        try refresh()
        toast = "Previous settings restored."
    }

    func recover() {
        defer { pending = store?.hasPendingOperation ?? false }
        do {
            let restored = try useStore().recover(in: profile(), idle: requireIdle)
            try refresh()
            toast = restored ? "The files were restored to their state before the interrupted write." : "The recovery journal was checked."
        } catch { self.error = StudioError.message(for: error) }
    }

    func exportRecovery() {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.canCreateDirectories = true
        dialog.prompt = t("Export")
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let exported = try useStore().exportPendingBackup(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([exported])
        } catch { self.error = StudioError.message(for: error) }
    }

    func openStorage() { NSWorkspace.shared.open(appRoot) }

    func latestOperation(for pilot: Pilot) -> ProfileOperation? {
        history.first { $0.target.id == pilot.id && $0.target.accountID == pilot.accountID && $0.profilePath == catalog.profilePath }
    }

    private func useStore() throws -> StudioStore {
        guard let store else { throw StudioError.unavailable("The app’s storage is unavailable.") }
        return store
    }

    private func profile() throws -> ProfileIO {
        guard let path = catalog.profilePath else { throw StudioError.unavailable("Connect the settings_Default folder first.") }
        let profile = try ProfileIO(url: URL(fileURLWithPath: path))
        guard try profile.identity() == catalog.profileIdentity else {
            throw StudioError.conflict("The Default folder was replaced. Reconnect it and check your pilot links.")
        }
        return profile
    }

    private func updateProfile(_ url: URL) throws {
        let profile = try ProfileIO(url: url)
        let identity = try profile.identity()
        var updated = catalog
        if updated.profilePath != profile.url.path || updated.profileIdentity != identity { updated.pilots = [] }
        updated.profilePath = profile.url.path
        updated.profileIdentity = identity
        try useStore().saveCatalog(updated)
        catalog = updated
        route = .library
    }

    private func refresh() throws {
        let store = try useStore()
        pending = store.hasPendingOperation
        bundles = try store.bundles()
        history = try store.history()
    }

    private func createDemo() throws {
        let folder = appRoot.appendingPathComponent("Mock_tranquility/settings_Default", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try updateProfile(folder)
        let a = Pilot(characterID: "9000000001", accountID: "10001", name: "Aster Vale", accountLabel: "Main")
        let b = Pilot(characterID: "9000000002", accountID: "10002", name: "Nova Dusk", accountLabel: "Alt")
        let c = Pilot(characterID: "9000000003", accountID: "10002", name: "Iona Vex", accountLabel: "Alt")
        for pilot in [a, b, c] {
            try Data("demo-account-\(pilot.accountID)".utf8).write(to: folder.appendingPathComponent(SettingsKind.account.filename(id: pilot.accountID)))
            try Data("demo-character-\(pilot.id)".utf8).write(to: folder.appendingPathComponent(SettingsKind.character.filename(id: pilot.id)))
        }
        catalog.pilots = [a, b, c]
        let store = try useStore()
        try store.saveCatalog(catalog)
        for name in ["MacBook", "iPad", "KyuconG27P"] { try store.capture(name, pilot: a, from: profile(), idle: {}) }
    }
}
