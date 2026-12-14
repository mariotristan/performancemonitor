import Foundation

/// Which Linux distribution a home server runs, read from `/etc/os-release`.
public struct HomeServerDistro: Equatable, Sendable {
    /// The `ID=` value, lowercased, such as "ubuntu".
    public let id: String
    /// The `PRETTY_NAME=` value, such as "Ubuntu 24.04.1 LTS".
    public let name: String?
    /// The logo to show: a `distro-<logo>` resource. "linux" is the generic one.
    public let logo: String

    public init(id: String, name: String?, logo: String) {
        self.id = id; self.name = name; self.logo = logo
    }

    private static let logos: [String: String] = [
        "ubuntu": "ubuntu", "fedora": "fedora", "debian": "debian",
        "arch": "archlinux", "archarm": "archlinux", "endeavouros": "archlinux",
        "linuxmint": "linuxmint", "opensuse": "opensuse", "opensuse-leap": "opensuse",
        "opensuse-tumbleweed": "opensuse", "sles": "opensuse",
        "rhel": "redhat", "centos": "centos", "alpine": "alpinelinux",
        "raspbian": "raspberrypi", "nixos": "nixos", "rocky": "rockylinux",
        "almalinux": "almalinux", "kali": "kalilinux", "manjaro": "manjaro", "pop": "popos"
    ]

    /// Nil when the output has no `ID=` line. An unknown distro gets the generic
    /// Linux logo, after a try at the families named in `ID_LIKE=`.
    public static func parse(_ lines: [String]) -> HomeServerDistro? {
        var values: [String: String] = [:]
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq])
            var value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let q = value.first, q == "\"" || q == "'", value.last == q {
                value = String(value.dropFirst().dropLast())
            }
            values[key] = value
        }
        guard let id = values["ID"]?.lowercased(), !id.isEmpty, id.count <= 64 else { return nil }
        let like = (values["ID_LIKE"] ?? "").lowercased().split(whereSeparator: { $0 == " " }).map(String.init)
        let logo = ([id] + like).lazy.compactMap { logos[$0] }.first ?? "linux"
        let name = values["PRETTY_NAME"].flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }
        return HomeServerDistro(id: id, name: name, logo: logo)
    }
}
