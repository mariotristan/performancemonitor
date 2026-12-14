import Foundation
import PerformanceAppCore

/// Runs the fixed home server probe over `/usr/bin/ssh`.
///
/// Key-based only: `BatchMode=yes` means ssh never prompts, and host keys are
/// checked strictly against the user's known_hosts (never auto-accepted). Host and
/// user are validated first, so nothing unvalidated can reach the command line.
enum SSHRunner {
    enum Failure: Error, Equatable {
        case hostKeyUnknown, authFailed, unreachable, timedOut, other
    }

    static func run(script: String, host: String, user: String, keyPath: String,
                    timeout: TimeInterval) -> Result<String, Failure> {
        guard HomeServerRules.isValidHost(host), HomeServerRules.isValidUser(user) else { return .failure(.other) }

        let trimmed = keyPath.trimmingCharacters(in: .whitespaces)
        let expanded = trimmed.hasPrefix("~") ? (trimmed as NSString).expandingTildeInPath : trimmed
        guard !expanded.isEmpty, !expanded.hasPrefix("-"), !expanded.contains("\0") else { return .failure(.other) }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), !isDirectory.boolValue
        else { return .failure(.other) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = [
            "-i", expanded,
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5",
            "-o", "StrictHostKeyChecking=yes",
            "-o", "IdentitiesOnly=yes",
            "-T", "\(user)@\(host)",
            script,
        ]
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        do { try process.run() } catch { return .failure(.other) }

        let timedOut = LockedFlag()
        let killer = DispatchWorkItem { timedOut.set(); if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

        // Drain stderr on its own thread so neither pipe can fill and block ssh.
        let errBox = DataBox()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            errBox.data = err.fileHandleForReading.readDataToEndOfFile()
            drained.signal()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        drained.wait()
        process.waitUntilExit()
        killer.cancel()

        if timedOut.value { return .failure(.timedOut) }
        let stderr = String(decoding: errBox.data, as: UTF8.self)
        if process.terminationStatus == 0 {
            return .success(String(decoding: outData, as: UTF8.self))
        }
        return .failure(failure(fromStderr: stderr, status: process.terminationStatus))
    }

    static func failure(fromStderr stderr: String, status: Int32) -> Failure {
        if stderr.contains("Host key verification failed") { return .hostKeyUnknown }
        if stderr.contains("Permission denied") { return .authFailed }
        for marker in ["Connection refused", "No route to host", "timed out", "Could not resolve"]
        where stderr.contains(marker) { return .unreachable }
        return status == 255 ? .unreachable : .other
    }

    private final class LockedFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var flag = false
        func set() { lock.lock(); flag = true; lock.unlock() }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    }

    private final class DataBox: @unchecked Sendable { var data = Data() }
}
