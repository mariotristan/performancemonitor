import Foundation

/// One disk as the Home server tile shows it: possibly renamed.
public struct HomeServerDiskRow: Equatable, Identifiable, Sendable {
    public let mount: String
    public let label: String
    public let totalBytes: Int
    public let usedBytes: Int
    public let usedFraction: Double
    public var id: String { mount }
}

/// Which disks of a home server the user hid, and the names they gave, keyed by mount path.
/// Mounts that are not currently present stay in here, so an unplugged drive is not forgotten.
public struct DiskPreferences: Equatable, Codable, Sendable {
    public var hiddenMounts: Set<String>
    public var names: [String: String]

    public init(hiddenMounts: Set<String> = [], names: [String: String] = [:]) {
        self.hiddenMounts = hiddenMounts; self.names = names
    }

    public func isHidden(_ mount: String) -> Bool { hiddenMounts.contains(mount) }

    /// The custom name, trimmed; nil when blank.
    public func customName(for mount: String) -> String? {
        let n = (names[mount] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? nil : n
    }

    public mutating func setHidden(_ hidden: Bool, for mount: String) {
        if hidden { hiddenMounts.insert(mount) } else { hiddenMounts.remove(mount) }
    }

    /// A blank name removes the entry.
    public mutating func setName(_ name: String, for mount: String) {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { names[mount] = nil } else { names[mount] = name }
    }

    /// Every mount worth listing in settings: the present ones in order, then remembered absent ones.
    public func knownMounts(present: [HomeServerDisk]) -> [(mount: String, isPresent: Bool)] {
        let live = present.map(\.mount)
        let extra = hiddenMounts.union(names.keys).subtracting(live).sorted()
        return live.map { ($0, true) } + extra.map { ($0, false) }
    }

    /// The disks to show: hidden ones removed, names applied. If everything is hidden the
    /// root disk (else the first) is shown anyway.
    public func rows(for disks: [HomeServerDisk]) -> [HomeServerDiskRow] {
        var shown = disks.filter { !isHidden($0.mount) }
        if shown.isEmpty, let fallback = disks.first(where: { $0.mount == "/" }) ?? disks.first { shown = [fallback] }
        return shown.map {
            HomeServerDiskRow(mount: $0.mount, label: customName(for: $0.mount) ?? $0.mount,
                              totalBytes: $0.totalBytes, usedBytes: $0.usedBytes, usedFraction: $0.usedFraction)
        }
    }
}
