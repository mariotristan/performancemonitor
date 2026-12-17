import Foundation
import PerformanceAppCore

/// Checks the user's home server for the dashboard's Home server tile.
///
/// Makes no request of any kind (SSH or HTTP) unless the host and user are valid.
/// Polls from the tile's `.task`, so nothing runs while the tile is hidden.
@MainActor
final class HomeServerMonitor: ObservableObject {
    struct ServiceResult: Equatable, Identifiable {
        let service: HomeServerService
        let check: ServiceCheck
        var id: String { service.id }
    }

    struct Snapshot: Equatable {
        let reading: HomeServerReading?
        let services: [ServiceResult]
        let failure: SSHRunner.Failure?
    }

    enum State: Equatable {
        case notConfigured
        case checking
        case loaded(Snapshot)
        case failed(SSHRunner.Failure)
    }

    @Published private(set) var state: State = .checking
    @Published var host: String { didSet { defaults.set(host, forKey: keys.host) } }
    @Published var user: String { didSet { defaults.set(user, forKey: keys.user) } }
    @Published var keyPath: String { didSet { defaults.set(keyPath, forKey: keys.keyPath) } }
    @Published var servicesText: String { didSet { defaults.set(servicesText, forKey: keys.services) } }

    @Published var name: String { didSet { defaults.set(name, forKey: keys.name) } }
    /// Disks the user hid or renamed, by mount path (kept for mounts that are absent now).
    @Published var diskPreferences: DiskPreferences { didSet { Self.store(diskPreferences, in: defaults, key: keys.disks) } }

    let slot: Int
    private let keys: Keys

    private struct Keys {
        let host: String, user: String, keyPath: String, services: String, name: String, disks: String
        init(slot: Int) {
            let p = HomeServerSlot.keyPrefix(slot: slot)
            host = p + ".host"; user = p + ".user"
            keyPath = p + ".keyPath"; services = p + ".services"; name = p + ".name"; disks = p + ".disks"
        }
    }
    static let defaultKeyPath = "~/.ssh/id_ed25519"
    private let defaults = UserDefaults.standard
    private static let interval: Duration = .seconds(30)
    private static let unconfiguredInterval: Duration = .seconds(5)
    private static let sshTimeout: TimeInterval = 10

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 3
        c.timeoutIntervalForResource = 3
        c.waitsForConnectivity = false
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    init(slot: Int) {
        let slot = min(max(slot, 1), HomeServerSlot.count)
        self.slot = slot
        let keys = Keys(slot: slot)
        self.keys = keys
        let d = UserDefaults.standard
        host = d.string(forKey: keys.host) ?? ""
        user = d.string(forKey: keys.user) ?? ""
        keyPath = d.string(forKey: keys.keyPath) ?? Self.defaultKeyPath
        servicesText = d.string(forKey: keys.services) ?? ""
        name = d.string(forKey: keys.name) ?? ""
        diskPreferences = d.data(forKey: keys.disks).flatMap { try? JSONDecoder().decode(DiskPreferences.self, from: $0) } ?? DiskPreferences()
    }

    private static func store(_ prefs: DiskPreferences, in defaults: UserDefaults, key: String) {
        if let data = try? JSONEncoder().encode(prefs) { defaults.set(data, forKey: key) }
    }

    /// The slot's default localized title ("Home server", "Home server 2", ...).
    var defaultTitle: String { HomeServerSlot.tile(forSlot: slot)?.title ?? String(localized: "Home server") }

    /// What the tile and its settings show: the custom name, else the default title.
    func displayName(default defaultTitle: String) -> String {
        HomeServerSlot.displayName(custom: name, defaultTitle: defaultTitle)
    }

    private var isConfigured: Bool {
        HomeServerRules.isValidHost(host) && HomeServerRules.isValidUser(user)
    }

    func poll() async {
        while !Task.isCancelled {
            await refresh()
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: isConfigured ? Self.interval : Self.unconfiguredInterval)
        }
    }

    func refresh() async {
        guard isConfigured else {
            if state != .notConfigured { state = .notConfigured }
            return
        }
        let host = host, user = user, keyPath = keyPath, servicesText = servicesText, timeout = Self.sshTimeout
        let services = HomeServerRules.services(fromSettingsText: servicesText, host: host)
        if case .notConfigured = state { state = .checking }

        let sshTask = Task.detached(priority: .utility) { () -> Result<String, SSHRunner.Failure> in
            SSHRunner.run(script: HomeServerProbe.script, host: host, user: user,
                          keyPath: keyPath, timeout: timeout)
        }
        async let checks = Self.check(services, session: session)

        let result = await sshTask.value
        let serviceResults = await checks
        // Settings may have changed while this ran; drop a stale result.
        guard isConfigured, self.host == host, self.user == user,
              self.keyPath == keyPath, self.servicesText == servicesText else { return }

        let new: State
        switch result {
        case .success(let output):
            if let reading = HomeServerProbe.parse(output) {
                new = .loaded(Snapshot(reading: reading, services: serviceResults, failure: nil))
            } else {
                new = .loaded(Snapshot(reading: nil, services: serviceResults, failure: .other))
            }
        case .failure(let failure):
            new = serviceResults.isEmpty
                ? .failed(failure)
                : .loaded(Snapshot(reading: nil, services: serviceResults, failure: failure))
        }
        if new != state { state = new }
    }

    private nonisolated static func check(_ services: [HomeServerService],
                                          session: URLSession) async -> [ServiceResult] {
        await withTaskGroup(of: (Int, ServiceResult).self) { group in
            for (index, service) in services.enumerated() {
                group.addTask { (index, ServiceResult(service: service, check: await probe(service, session: session))) }
            }
            var out: [(Int, ServiceResult)] = []
            for await item in group { out.append(item) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private nonisolated static func probe(_ service: HomeServerService, session: URLSession) async -> ServiceCheck {
        var request = URLRequest(url: service.url, timeoutInterval: 3)
        request.httpMethod = "GET"
        let start = ContinuousClock.now
        do {
            let (data, response) = try await session.data(for: request, delegate: RedirectRefuser())
            let elapsed = ContinuousClock.now - start
            let ms = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            return HomeServerRules.check(statusCode: (response as? HTTPURLResponse)?.statusCode,
                                         milliseconds: ms, body: data)
        } catch {
            return .down
        }
    }
}

/// Refuses every redirect, so a service can never send the app to another host.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if let from = task.originalRequest?.url, let to = request.url,
           HomeServerRules.allowsRedirect(from: from, to: to) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}
