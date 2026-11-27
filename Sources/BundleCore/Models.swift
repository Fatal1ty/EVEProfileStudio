import Foundation

public enum StudioError: LocalizedError {
    case invalid(StudioText), unavailable(StudioText), conflict(StudioText)
    case interrupted(Error, Error)

    public var message: StudioText {
        switch self {
        case .invalid(let reason), .unavailable(let reason), .conflict(let reason):
            return reason
        case .interrupted(let cause, let recovery):
            return StudioText("The write was interrupted: %@\nRecovery is not possible yet: %@\nThe backup has been kept.",
                              Self.message(for: cause), Self.message(for: recovery))
        }
    }

    public var errorDescription: String? { message.translated(in: .english) }

    public static func message(for error: Error) -> StudioText {
        if let studioError = error as? Self { return studioError.message }
        let underlying = error as NSError
        if let path = underlying.userInfo[NSFilePathErrorKey] as? String {
            return StudioText("Could not access %@ (%@, code %@).",
                              .verbatim(path), .verbatim(underlying.domain), .verbatim(String(underlying.code)))
        }
        return StudioText("The operation could not be completed (%@, code %@).",
                          .verbatim(underlying.domain), .verbatim(String(underlying.code)))
    }
}

public struct Pilot: Codable, Hashable, Identifiable {
    public let characterID: String
    public let accountID: String
    public var name: String
    public var accountLabel: String
    public var id: String { characterID }
    public var nameText: StudioText { name.isEmpty ? StudioText("Pilot %@", .verbatim(characterID)) : .verbatim(name) }
    public var accountText: StudioText { accountLabel.isEmpty ? StudioText("Account %@", .verbatim(accountID)) : .verbatim(accountLabel) }

    public init(characterID: String, accountID: String, name: String = "", accountLabel: String = "") {
        self.characterID = characterID
        self.accountID = accountID
        self.name = name
        self.accountLabel = accountLabel
    }
}

public struct Catalog: Codable {
    public var profilePath: String?
    public var profileIdentity: String?
    public var pilots: [Pilot]

    public init(profilePath: String? = nil, profileIdentity: String? = nil, pilots: [Pilot] = []) {
        self.profilePath = profilePath
        self.profileIdentity = profileIdentity
        self.pilots = pilots
    }
}

public enum SettingsKind: String, Codable, CaseIterable {
    case account = "user"
    case character = "char"

    public func filename(id: String) -> String { "core_\(rawValue)_\(id).dat" }
    public static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 20 && id.utf8.allSatisfy { (48...57).contains($0) }
    }
}

public struct FileStamp: Hashable {
    public let modificationDate: Date?
    public let size: Int
    public let fingerprint: UInt32
    public let inode: UInt64?
}

public struct ProfileScan {
    public let accounts: [String: FileStamp]
    public let characters: [String: FileStamp]

    public func changedAccounts(since older: ProfileScan) -> [String] {
        accounts.keys.filter { accounts[$0] != older.accounts[$0] }.sorted()
    }

    public func changedCharacters(since older: ProfileScan) -> [String] {
        characters.keys.filter { characters[$0] != older.characters[$0] }.sorted()
    }
}

// CRC-32 is an accidental-corruption checksum, not an authenticity mechanism.
public enum Checksum {
    private static let table: [UInt32] = (0..<256).map {
        var n = UInt32($0)
        for _ in 0..<8 { n = (n >> 1) ^ ((n & 1) == 1 ? 0xedb88320 : 0) }
        return n
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var state: UInt32 = 0xffffffff
        for byte in data { state = (state >> 8) ^ table[Int((state ^ UInt32(byte)) & 0xff)] }
        return state ^ 0xffffffff
    }
}

struct Payload: Codable {
    let data: Data
    let crc32: UInt32

    init(_ data: Data) {
        self.data = data
        self.crc32 = Checksum.crc32(data)
    }

    func verify() throws {
        guard !data.isEmpty, data.count <= ProfileIO.maxSettingsBytes, crc32 == Checksum.crc32(data) else {
            throw StudioError.invalid("The settings file or its checksum is invalid.")
        }
    }
}

public struct SettingsPair: Codable {
    let account: Payload
    let character: Payload
    public var byteCount: Int { account.data.count + character.data.count }

    init(account: Data, character: Data) {
        self.account = Payload(account)
        self.character = Payload(character)
    }

    func verify() throws {
        try account.verify()
        try character.verify()
    }

    func data(_ kind: SettingsKind) -> Data {
        kind == .account ? account.data : character.data
    }
}

public struct BundleSnapshot: Codable, Identifiable {
    public let id: UUID
    public let name: String
    public let createdAt: Date
    public let source: Pilot
    public let pair: SettingsPair
    let version: Int

    init(name: String, source: Pilot, pair: SettingsPair) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
        self.source = source
        self.pair = pair
        self.version = 1
    }

    func verify() throws {
        guard version == 1 else { throw StudioError.invalid("This bundle version is not supported.") }
        try pair.verify()
    }
}

public struct ProfileOperation: Codable, Identifiable {
    public enum Kind: String, Codable { case apply, restore }
    public let id: UUID
    public let date: Date
    public let kind: Kind
    public let bundleName: String
    public let target: Pilot
    public let profilePath: String
    public let restoredOperationID: UUID?
    let profileIdentity: String
    let before: SettingsPair
    let after: SettingsPair

    init(kind: Kind, bundleName: String, target: Pilot, profile: ProfileIO, before: SettingsPair, after: SettingsPair, restoredOperationID: UUID? = nil) throws {
        self.id = UUID()
        self.date = Date()
        self.kind = kind
        self.bundleName = bundleName
        self.target = target
        self.profilePath = profile.url.path
        self.profileIdentity = try profile.identity()
        self.before = before
        self.after = after
        self.restoredOperationID = restoredOperationID
    }
}
