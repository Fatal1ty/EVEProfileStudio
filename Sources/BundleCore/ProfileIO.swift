import Foundation

public struct ProfileIO {
    public static let maxSettingsBytes = 16 * 1024 * 1024
    public let url: URL
    private let fm = FileManager.default

    public init(url: URL) throws {
        guard url.isFileURL else { throw StudioError.invalid("Choose a local settings_Default folder.") }
        let normalized = url.standardizedFileURL
        self.url = normalized.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(normalized.lastPathComponent, isDirectory: true)
        _ = try identity()
    }

    public static func discover(in root: URL) -> [URL] {
        let physicalRoot = root.resolvingSymlinksInPath()
        let folders = (try? FileManager.default.contentsOfDirectory(at: physicalRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return folders
            .filter { $0.lastPathComponent.lowercased().hasSuffix("tranquility") }
            .map { $0.appendingPathComponent("settings_Default", isDirectory: true) }
            .filter { (try? ProfileIO(url: $0)) != nil }
            .sorted { $0.path < $1.path }
    }

    public func identity() throws -> String {
        guard url.isFileURL, url.lastPathComponent == "settings_Default" else {
            throw StudioError.invalid("Choose the settings_Default folder itself.")
        }
        let attributes = try fm.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              url.resolvingSymlinksInPath().path == url.path,
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else {
            throw StudioError.invalid("settings_Default must be a regular folder, not a symbolic link.")
        }
        return "\(device):\(inode)"
    }

    public func scan() throws -> ProfileScan {
        _ = try identity()
        var accounts: [String: FileStamp] = [:]
        var characters: [String: FileStamp] = [:]
        for file in try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            let name = file.lastPathComponent
            for kind in SettingsKind.allCases where name.hasPrefix("core_\(kind.rawValue)_") && name.hasSuffix(".dat") {
                let id = String(name.dropFirst("core_\(kind.rawValue)_".count).dropLast(4))
                guard SettingsKind.isValidID(id) else { continue }
                // A legacy symlink is not a candidate: writing it could affect an unrelated pilot.
                let attrs = try fm.attributesOfItem(atPath: file.path)
                guard attrs[.type] as? FileAttributeType == .typeRegular else { continue }
                let data = try read(kind, id: id)
                let stamp = FileStamp(modificationDate: attrs[.modificationDate] as? Date, size: data.count, fingerprint: Checksum.crc32(data), inode: (attrs[.systemFileNumber] as? NSNumber)?.uint64Value)
                if kind == .account { accounts[id] = stamp } else { characters[id] = stamp }
            }
        }
        return ProfileScan(accounts: accounts, characters: characters)
    }

    func readPair(_ pilot: Pilot) throws -> SettingsPair {
        let pair = try SettingsPair(account: read(.account, id: pilot.accountID), character: read(.character, id: pilot.characterID))
        try pair.verify()
        return pair
    }

    func read(_ kind: SettingsKind, id: String) throws -> Data {
        let file = try fileURL(kind, id: id)
        let attrs = try fm.attributesOfItem(atPath: file.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.intValue, (1...Self.maxSettingsBytes).contains(size) else {
            throw StudioError.invalid(StudioText("Not a regular, nonempty file: %@. Symbolic links are not supported.", .verbatim(file.lastPathComponent)))
        }
        let data = try Data(contentsOf: file)
        guard data.count == size else {
            throw StudioError.conflict(StudioText("The file %@ changed while it was being read.", .verbatim(file.lastPathComponent)))
        }
        return data
    }

    func write(_ data: Data, _ kind: SettingsKind, id: String) throws {
        _ = try read(kind, id: id)
        try data.write(to: fileURL(kind, id: id), options: .atomic)
        guard try read(kind, id: id) == data else {
            throw StudioError.conflict(StudioText("The written file %@ did not pass verification.", .verbatim(kind.filename(id: id))))
        }
    }

    private func fileURL(_ kind: SettingsKind, id: String) throws -> URL {
        _ = try identity()
        guard SettingsKind.isValidID(id) else { throw StudioError.invalid("The settings file ID is invalid.") }
        return url.appendingPathComponent(kind.filename(id: id))
    }
}
