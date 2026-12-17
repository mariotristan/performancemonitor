import Foundation
import Combine
import PerformanceAppCore

/// Sends the notifications for the Services, AI Usage and Ollama tiles.
///
/// Those monitors normally only run while their tile is on screen, which is no
/// use for an alert. Each alert here is opt-in (Settings → Alerts, off by
/// default), and turning one on starts that one monitor's background polling;
/// turning it off, or switching all alerts off, stops it again. With every
/// toggle off nothing is requested while the dashboard is closed.
///
/// Whether to notify is decided by the pure deciders in `PerformanceAppCore`;
/// this class only wires them to the monitors and to `AlertService`.
@MainActor
final class ServiceAlertCoordinator {
    private let alerts: AlertService
    private let services: ServiceStatusMonitor
    private let ai: AIUsageMonitor
    private let ollama: OllamaMonitor
    private let homeServers: [HomeServerMonitor]
    private var cancellables = Set<AnyCancellable>()

    private var outageOn = false
    private var copilotOn = false
    private var ollamaOn = false

    private var providerDeciders: [String: ProviderAlertDecider] = [:]
    private var copilotDecider = CopilotCreditAlertDecider()
    private var ollamaDecider = OllamaAlertDecider()

    private var homeServerEnabled = HomeServerAlertDecider.Enabled(disk: false, diskWarning: false,
                                                                    containers: false, unreachable: false)
    private var homeServerDeciders: [Int: HomeServerAlertDecider] = [:]

    init(alerts: AlertService, services: ServiceStatusMonitor, ai: AIUsageMonitor, ollama: OllamaMonitor,
         homeServers: [HomeServerMonitor]) {
        self.homeServers = homeServers
        self.alerts = alerts
        self.services = services
        self.ai = ai
        self.ollama = ollama

        // Switches: start or stop the monitor's own background polling.
        follow(alerts.$serviceOutageAlerts) { [weak self] on in
            guard let self else { return }
            outageOn = on
            providerDeciders = [:]
            on ? services.startBackgroundPolling() : services.stopBackgroundPolling()
        }
        follow(alerts.$copilotCreditAlerts) { [weak self] on in
            guard let self else { return }
            copilotOn = on
            copilotDecider.reset()
            ai.setBackgroundPolling(on, for: .creditAlert)
        }
        follow(alerts.$ollamaStoppedAlerts) { [weak self] on in
            guard let self else { return }
            ollamaOn = on
            ollamaDecider.reset()
            on ? ollama.startBackgroundPolling() : ollama.stopBackgroundPolling()
        }

        // Home servers: any of the three kinds starts background checks of every
        // configured server; with all three off nothing is contacted while the
        // dashboard is closed. A change of switches starts every decider afresh.
        for (publisher, keyPath) in [
            (alerts.$homeServerDiskAlerts, \HomeServerAlertDecider.Enabled.disk),
            (alerts.$homeServerDiskWarningAlerts, \HomeServerAlertDecider.Enabled.diskWarning),
            (alerts.$homeServerContainerAlerts, \HomeServerAlertDecider.Enabled.containers),
            (alerts.$homeServerUnreachableAlerts, \HomeServerAlertDecider.Enabled.unreachable),
        ] {
            follow(publisher) { [weak self] on in
                guard let self else { return }
                homeServerEnabled[keyPath: keyPath] = on
                homeServerDeciders = [:]
                let any = homeServerEnabled.disk || homeServerEnabled.containers || homeServerEnabled.unreachable
                for monitor in homeServers { any ? monitor.startBackgroundPolling() : monitor.stopBackgroundPolling() }
            }
        }
        for monitor in homeServers {
            monitor.$lastPoll.dropFirst().sink { [weak self, weak monitor] _ in
                guard let self, let monitor else { return }
                observe(homeServer: monitor)
            }.store(in: &cancellables)
        }

        // Readings: one observation per poll, whoever made the poll.
        services.$readings.sink { [weak self] in self?.observe(readings: $0) }.store(in: &cancellables)
        ai.$copilot.sink { [weak self] in self?.observe(copilot: $0) }.store(in: &cancellables)
        ollama.$state.sink { [weak self] in self?.observe(ollama: $0) }.store(in: &cancellables)
    }

    /// A toggle counts only while the master "enable all alerts" switch is on.
    private func follow(_ toggle: Published<Bool>.Publisher, _ apply: @escaping (Bool) -> Void) {
        toggle.combineLatest(alerts.$allAlertsEnabled) { $0 && $1 }
            .removeDuplicates()
            .sink(receiveValue: apply)
            .store(in: &cancellables)
    }

    // MARK: Providers

    private func observe(readings: [String: ServiceStatusMonitor.Reading]) {
        guard outageOn else { return }
        for provider in ServiceStatusMonitor.providers {
            var health: ServiceHealth?
            var status: ProviderStatus?
            switch readings[provider.id] {
            case .status(let s)?: health = s.health; status = s
            case .unavailable?:   health = nil
            case .loading?, nil:  continue
            }
            var decider = providerDeciders[provider.id] ?? ProviderAlertDecider()
            let transition = decider.observe(health)
            providerDeciders[provider.id] = decider
            guard let transition, let status else { continue }
            switch transition {
            case .worsened(.outage):
                alerts.post(title: String(format: String(localized: "%@ reports an outage"), provider.name),
                            body: status.summary, kind: "service-\(provider.id)")
            case .worsened:
                alerts.post(title: String(format: String(localized: "%@ reports a problem"), provider.name),
                            body: status.summary, kind: "service-\(provider.id)")
            case .recovered:
                alerts.post(title: String(format: String(localized: "%@ is back to normal"), provider.name),
                            body: status.summary, kind: "service-\(provider.id)")
            }
        }
    }

    // MARK: Copilot

    private func observe(copilot: AIUsageMonitor.CopilotState) {
        guard copilotOn, case .ready(let quota, _) = copilot else { return }
        let threshold = alerts.copilotAlertThresholdPercent
        guard copilotDecider.observe(used: quota.used, included: quota.included,
                                     thresholdPercent: threshold, resetDate: quota.resetDate) else { return }
        let percent = Int((quota.fractionUsed * 100).rounded(.down))
        let left = quota.remaining.formatted()
        let body: String
        if let reset = quota.resetDate {
            body = String(format: String(localized: "%@ credits left, resets %@"), left,
                          reset.formatted(.dateTime.month(.abbreviated).day()))
        } else {
            body = String(format: String(localized: "%@ credits left"), left)
        }
        alerts.post(title: String(format: String(localized: "Copilot credits at %d%%"), percent),
                    body: body, kind: "copilot")
    }

    // MARK: Home servers

    private func observe(homeServer monitor: HomeServerMonitor) {
        let observation: HomeServerObservation
        switch monitor.state {
        case .notConfigured, .checking: return
        case .failed: observation = .unreachable
        case .loaded(let snapshot):
            if let reading = snapshot.reading {
                observation = .reading(reading, disks: monitor.diskPreferences.rows(for: reading.disks))
            } else {
                observation = .unreachable
            }
        }
        var decider = homeServerDeciders[monitor.slot] ?? HomeServerAlertDecider()
        let events = decider.observe(observation, enabled: homeServerEnabled)
        homeServerDeciders[monitor.slot] = decider

        let server = monitor.displayName(default: monitor.defaultTitle)
        for event in events {
            switch event {
            case .diskCritical(let label, let fraction), .diskElevated(let label, let fraction):
                let critical: Bool
                if case .diskCritical = event { critical = true } else { critical = false }
                alerts.post(title: String(format: critical ? String(localized: "%@: disk almost full")
                                                           : String(localized: "%@: disk filling up"), server),
                            body: String(format: String(localized: "%@ is %d%% full"), label, Int((fraction * 100).rounded(.down))),
                            kind: "homeserver-\(monitor.slot)-disk")
            case .containersTrouble(let names):
                alerts.post(title: String(format: String(localized: "%@: container trouble"), server),
                            body: names.joined(separator: ", "), kind: "homeserver-\(monitor.slot)-containers")
            case .hostUnreachable:
                alerts.post(title: String(format: String(localized: "%@ is not answering"), server),
                            body: String(format: String(localized: "No answer from %@"), monitor.host),
                            kind: "homeserver-\(monitor.slot)-reachable")
            case .hostRecovered:
                alerts.post(title: String(format: String(localized: "%@ is back"), server),
                            body: String(localized: "It answers again"), kind: "homeserver-\(monitor.slot)-reachable")
            }
        }
    }

    // MARK: Ollama

    private func observe(ollama state: OllamaMonitor.State) {
        guard ollamaOn else { return }
        let running: Bool
        switch state {
        case .checking: return
        case .notRunning: running = false
        case .running: running = true
        }
        guard ollamaDecider.observe(running: running) else { return }
        alerts.post(title: String(localized: "Ollama stopped responding"),
                    body: String(format: String(localized: "No answer from %@"), ollama.address),
                    kind: "ollama")
    }
}
