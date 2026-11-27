import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public final class StudioStore {
    public typealias IdleCheck = () throws -> Void
    public let root: URL
    private let fm = FileManager.default
    private var bundlesURL: URL { root.appendingPathComponent("Bundles", isDirectory: true) }
    private var historyURL: URL { root.appendingPathComponent("History", isDirectory: true) }
    private var catalogURL: URL { root.appendingPathComponent("catalog.json") }
    private var pendingURL: URL { root.appendingPathComponent("pending.json") }
    public var hasPendingOperation: Bool { fm.fileExists(atPath: pendingURL.path) }

    public init(root: URL) throws {
        self.root = root.standardizedFileURL
        try fm.createDirectory(at: self.root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: bundlesURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: historyURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    public func catalog() throws -> Catalog {
        guard fm.fileExists(atPath: catalogURL.path) else { return Catalog() }
        return try decode(Catalog.self, at: catalogURL)
    }

    public func saveCatalog(_ catalog: Catalog) throws {
        try locked { try encode(catalog, to: catalogURL) }
    }

    public func bundles() throws -> [BundleSnapshot] {
        try list(BundleSnapshot.self, in: bundlesURL).sorted { $0.createdAt > $1.createdAt }
    }

    public func history() throws -> [ProfileOperation] {
        try list(ProfileOperation.self, in: historyURL).sorted { $0.date > $1.date }
    }

    @discardableResult
    public func capture(_ name: String, pilot: Pilot, from profile: ProfileIO, idle: IdleCheck) throws -> BundleSnapshot {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64, trimmed.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw StudioError.invalid("Enter a bundle name with 1 to 64 characters and no line breaks.")
        }
        return try locked {
            try idle()
            try requireNoPending()
            guard try !bundles().contains(where: { $0.name.compare(trimmed, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame }) else {
                throw StudioError.conflict("A bundle with this name already exists. Choose another name.")
            }
            let identity = try profile.identity()
            let pair = try profile.readPair(pilot)
            try idle()
            guard try profile.identity() == identity,
                  try SettingsKind.allCases.allSatisfy({ try profile.read($0, id: id(for: $0, target: pilot)) == pair.data($0) }) else {
                throw StudioError.conflict("The settings changed while being saved. Quit EVE and try again.")
            }
            let snapshot = BundleSnapshot(name: trimmed, source: pilot, pair: pair)
            try encode(snapshot, to: bundleURL(snapshot.id))
            return snapshot
        }
    }

    @discardableResult
    public func apply(_ bundle: BundleSnapshot, to pilot: Pilot, in profile: ProfileIO, idle: IdleCheck) throws -> ProfileOperation {
        try locked {
            try idle()
            try requireNoPending()
            let saved = try decode(BundleSnapshot.self, at: bundleURL(bundle.id))
            try saved.verify()
            let identity = try profile.identity()
            let before = try profile.readPair(pilot)
            let op = try ProfileOperation(kind: .apply, bundleName: saved.name, target: pilot, profile: profile, before: before, after: saved.pair)
            guard op.profileIdentity == identity else { throw StudioError.conflict("The Default folder changed during the operation.") }
            return try execute(op, profile: profile, idle: idle)
        }
    }

    @discardableResult
    public func restore(_ entry: ProfileOperation, in profile: ProfileIO, idle: IdleCheck) throws -> ProfileOperation {
        try locked {
            try idle()
            try requireNoPending()
            let saved = try decode(ProfileOperation.self, at: historyFile(entry.id))
            try validate(saved, in: profile)
            let current = try profile.readPair(saved.target)
            // Preserve the current files too, so restoring itself can be undone.
            let op = try ProfileOperation(kind: .restore, bundleName: saved.bundleName, target: saved.target, profile: profile, before: current, after: saved.before, restoredOperationID: saved.id)
            guard op.profileIdentity == saved.profileIdentity else { throw StudioError.conflict("The Default folder changed during recovery.") }
            return try execute(op, profile: profile, idle: idle)
        }
    }

    @discardableResult
    public func recover(in profile: ProfileIO, idle: IdleCheck) throws -> Bool {
        try locked {
            guard hasPendingOperation else { return false }
            try idle()
            let op = try decode(ProfileOperation.self, at: pendingURL)
            try validate(op, in: profile)
            // A history entry is the commit point; cleanup failure doesn't undo a commit.
            if fm.fileExists(atPath: historyFile(op.id).path) {
                try fm.removeItem(at: pendingURL)
                return false
            }
            try revertPending(op, in: profile, idle: idle)
            return true
        }
    }

    public func exportPendingBackup(to destination: URL) throws -> URL {
        try locked {
            let op = try decode(ProfileOperation.self, at: pendingURL)
            try op.before.verify()
            guard SettingsKind.isValidID(op.target.accountID), SettingsKind.isValidID(op.target.characterID) else {
                throw StudioError.invalid("The backup contains invalid IDs.")
            }
            let dir = destination.appendingPathComponent("EVE-recovery-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            do {
                for kind in SettingsKind.allCases {
                    try op.before.data(kind).write(to: dir.appendingPathComponent(kind.filename(id: id(for: kind, target: op.target))), options: .atomic)
                }
                let name = op.target.nameText.translated(in: .english)
                try "Previous settings for \(name).\nOriginal folder: \(op.profilePath)\nQuit EVE and the launcher, then check your current files before restoring.\n".write(to: dir.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
                return dir
            } catch {
                try? fm.removeItem(at: dir)
                throw error
            }
        }
    }

    private func execute(_ op: ProfileOperation, profile: ProfileIO, idle: IdleCheck) throws -> ProfileOperation {
        try validate(op, in: profile)
        for kind in SettingsKind.allCases {
            guard try profile.read(kind, id: id(for: kind, target: op.target)) == op.before.data(kind) else {
                throw StudioError.conflict("The destination files changed before writing.")
            }
        }
        try encode(op, to: pendingURL)
        do {
            for kind in SettingsKind.allCases {
                try idle()
                try requireSameFolder(op, in: profile)
                let targetID = id(for: kind, target: op.target)
                guard try profile.read(kind, id: targetID) == op.before.data(kind) else {
                    throw StudioError.conflict("A destination file changed during the operation.")
                }
                if op.before.data(kind) != op.after.data(kind) {
                    try profile.write(op.after.data(kind), kind, id: targetID)
                }
            }
            try idle()
            try requireSameFolder(op, in: profile)
            for kind in SettingsKind.allCases {
                guard try profile.read(kind, id: id(for: kind, target: op.target)) == op.after.data(kind) else {
                    throw StudioError.conflict("The written files did not match the expected contents.")
                }
            }
            try encode(op, to: historyFile(op.id))
        } catch {
            let cause = error
            do { try revertPending(op, in: profile, idle: idle) }
            catch { throw StudioError.interrupted(cause, error) }
            throw cause
        }
        try? fm.removeItem(at: pendingURL)
        return op
    }

    private func revertPending(_ op: ProfileOperation, in profile: ProfileIO, idle: IdleCheck) throws {
        try idle()
        try validate(op, in: profile)
        for kind in SettingsKind.allCases {
            let current = try profile.read(kind, id: id(for: kind, target: op.target))
            guard current == op.before.data(kind) || current == op.after.data(kind) else {
                throw StudioError.conflict("Another program changed the files after the interruption. They will not be overwritten automatically. You can export the backup.")
            }
        }
        for kind in SettingsKind.allCases {
            try idle()
            try requireSameFolder(op, in: profile)
            let targetID = id(for: kind, target: op.target)
            let current = try profile.read(kind, id: targetID)
            if current != op.before.data(kind) {
                guard current == op.after.data(kind) else { throw StudioError.conflict("A file changed during recovery.") }
                try profile.write(op.before.data(kind), kind, id: targetID)
            }
        }
        try fm.removeItem(at: pendingURL)
    }

    private func validate(_ op: ProfileOperation, in profile: ProfileIO) throws {
        try requireSameFolder(op, in: profile)
        try op.before.verify()
        try op.after.verify()
    }

    private func requireSameFolder(_ op: ProfileOperation, in profile: ProfileIO) throws {
        guard op.profilePath == profile.url.path, try profile.identity() == op.profileIdentity else {
            throw StudioError.conflict(StudioText("The original settings_Default folder was moved or replaced: %@", .verbatim(op.profilePath)))
        }
    }

    private func requireNoPending() throws {
        guard !hasPendingOperation else {
            throw StudioError.conflict("Recover the interrupted operation first.")
        }
    }

    private func id(for kind: SettingsKind, target: Pilot) -> String {
        kind == .account ? target.accountID : target.characterID
    }

    private func locked<T>(_ action: () throws -> T) throws -> T {
        let file = root.appendingPathComponent(".lock")
        let fd = file.path.withCString { open($0, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600) }
        guard fd >= 0 else { throw StudioError.unavailable("Could not open the library lock.") }
        defer { _ = close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw StudioError.conflict("Another instance of the app is using the library.")
        }
        defer { _ = flock(fd, LOCK_UN) }
        return try action()
    }

    private func bundleURL(_ id: UUID) -> URL { bundlesURL.appendingPathComponent("\(id.uuidString).json") }
    private func historyFile(_ id: UUID) -> URL { historyURL.appendingPathComponent("\(id.uuidString).json") }

    private func list<T: Decodable>(_ type: T.Type, in directory: URL) throws -> [T] {
        try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
            .map { try decode(type, at: $0) }
    }

    private func encode<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func decode<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        let attributes = try fm.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = (attributes[.size] as? NSNumber)?.intValue, (1...96 * 1024 * 1024).contains(size) else {
            throw StudioError.invalid(StudioText("Invalid library file: %@.", .verbatim(url.lastPathComponent)))
        }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}
