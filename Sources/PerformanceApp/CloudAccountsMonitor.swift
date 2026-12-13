import Foundation
import SQLite3
import PerformanceAppCore

/// Reads the local cloud CLI config files for the dashboard's Cloud accounts tile.
///
/// Read-only and offline: it opens a handful of config files under the home
/// directory, never spawns a process and never touches the network. It polls from
/// the tile's `.task`, so nothing is read while the dashboard is closed.
@MainActor
final class CloudAccountsMonitor: ObservableObject {
    enum State: Equatable {
        case checking
        case loaded(CloudSnapshot)
    }

    @Published private(set) var state: State = .checking

    private static let interval: Duration = .seconds(30)

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: Self.interval)
        }
    }

    func refresh() async {
        let snapshot = await Task.detached(priority: .utility) {
            CloudAccounts.snapshot(files: HomeFiles(), now: Date())
        }.value
        let new = State.loaded(snapshot)
        if new != state { state = new }
    }
}

/// Reads files under the user's home directory, by home-relative path only.
struct HomeFiles: CloudFileSource {
    private let home = NSHomeDirectory()

    /// The AWS secrets file is never needed; refuse it outright as defence in depth.
    private static let refused: Set<String> = [".aws/credentials"]

    private static func hasParentComponent(_ path: String) -> Bool {
        path.split(separator: "/", omittingEmptySubsequences: true).contains("..")
    }

    func data(at homeRelativePath: String) -> Data? {
        guard !Self.hasParentComponent(homeRelativePath) else { return nil }
        let normalized = (homeRelativePath as NSString).standardizingPath.lowercased()
        guard !Self.refused.contains(homeRelativePath.lowercased()), !Self.refused.contains(normalized) else { return nil }
        return try? Data(contentsOf: URL(fileURLWithPath: home).appendingPathComponent(homeRelativePath))
    }

    func fileNames(inHomeRelativeDirectory path: String) -> [String] {
        guard !Self.hasParentComponent(path) else { return [] }
        let url = URL(fileURLWithPath: home).appendingPathComponent(path)
        return (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    }

    func gcloudTokenExpiries() -> [String: String] {
        let path = URL(fileURLWithPath: home).appendingPathComponent(".config/gcloud/access_tokens.db").path
        var db: OpaquePointer?
        defer { if db != nil { sqlite3_close(db) } }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [:] }

        var statement: OpaquePointer?
        defer { if statement != nil { sqlite3_finalize(statement) } }
        guard sqlite3_prepare_v2(db, "SELECT account_id, token_expiry FROM access_tokens", -1, &statement, nil) == SQLITE_OK
        else { return [:] }

        var out: [String: String] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let account = sqlite3_column_text(statement, 0),
                  let expiry = sqlite3_column_text(statement, 1) else { continue }
            out[String(cString: account)] = String(cString: expiry)
        }
        return out
    }
}
