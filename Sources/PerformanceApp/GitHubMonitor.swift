import Foundation
import PerformanceAppCore

/// Which GitHub accounts the GitHub CLI has, and which is active, for the
/// dashboard's GitHub tile. It runs only `gh auth status`, which is read-only
/// (and asks GitHub whether each stored token still works, so it needs the
/// network). Polls from the tile's `.task`: nothing runs while the dashboard is
/// closed or the tile is hidden. Tokens are never read by this app.
@MainActor
final class GitHubMonitor: ObservableObject {
    enum State: Equatable {
        case checking
        case notInstalled
        case failed
        case loaded([GitHubAccount])
    }

    @Published private(set) var state: State = .checking

    private static let interval: Duration = .seconds(300)
    private nonisolated static let timeout: TimeInterval = 15
    private nonisolated static let candidates = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: Self.interval)
        }
    }

    func refresh() async {
        let timeout = Self.timeout
        let new = await Task.detached(priority: .utility) { () -> State in
            guard let gh = Self.candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
            else { return .notInstalled }
            if let out = Self.run(gh, GitHubAuth.jsonArguments, timeout: timeout),
               let accounts = GitHubAuth.parse(json: out.stdout) { return .loaded(accounts) }
            // An older gh has no --json; its text goes to stdout or stderr.
            guard let out = Self.run(gh, GitHubAuth.textArguments, timeout: timeout) else { return .failed }
            let accounts = GitHubAuth.parse(text: out.stdout + "\n" + out.stderr)
            if accounts.isEmpty, out.stdout.isEmpty, out.stderr.isEmpty { return .failed }
            return .loaded(accounts)
        }.value
        if new != state { state = new }
    }

    private nonisolated static func run(_ path: String, _ arguments: [String],
                                        timeout: TimeInterval) -> (stdout: String, stderr: String)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        // A fixed, small environment: no GH_TOKEN or other credentials passed on,
        // and nothing that could make gh ask a question.
        process.environment = ["HOME": NSHomeDirectory(),
                               "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",
                               "GH_PROMPT_DISABLED": "1", "NO_COLOR": "1", "GH_NO_UPDATE_NOTIFIER": "1"]
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

        final class Box: @unchecked Sendable { var data = Data() }
        let errBox = Box()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            errBox.data = err.fileHandleForReading.readDataToEndOfFile()
            drained.signal()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        drained.wait()
        process.waitUntilExit()
        killer.cancel()
        guard process.terminationReason == .exit else { return nil }
        return (String(decoding: outData.prefix(1 << 20), as: UTF8.self),
                String(decoding: errBox.data.prefix(1 << 20), as: UTF8.self))
    }
}
