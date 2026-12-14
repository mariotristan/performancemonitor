import Foundation
import SwiftUI
import AppKit
import PerformanceAppCore

/// Owns all user preferences: the persisted @Published values, their
/// UserDefaults writers, and the load-on-launch logic. Extracted from
/// MetricsEngine so the data engine no longer carries preference persistence
/// or app-level appearance / activation-policy manipulation.
///
/// Behaviour-preserving: every UserDefaults key string is identical to the
/// original engine implementation, and the didSet writers fire on the same
/// property changes. Preference changes that require engine-side action
/// (restarting the sample timer, restarting the ping timer, fetching/clearing
/// the public IP) are surfaced through the `on…Changed` callbacks, which the
/// engine wires up in its initializer.
@MainActor
final class SettingsStore: ObservableObject {

    // MARK: - Engine side-effect hooks (set by MetricsEngine)

    /// Fired when `refreshInterval` changes (engine restarts its sample timer).
    var onRefreshIntervalChanged: (() -> Void)?
    /// Fired when `pingServer` changes (engine clears ping history + restarts).
    var onPingServerChanged: (() -> Void)?
    /// Fired when `publicIPEnabled` changes (engine fetches or clears the IP).
    var onPublicIPEnabledChanged: ((Bool) -> Void)?

    /// Guards the load path so setting a property from stored defaults neither
    /// re-writes UserDefaults nor triggers the engine side-effect callbacks.
    private var isLoadingPreferences = false

    // MARK: - Preferences

    @Published var showInDock: Bool = true {
        didSet {
            guard !isLoadingPreferences else { return }
            NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
            UserDefaults.standard.set(showInDock, forKey: Pref.showInDock)
        }
    }

    @Published var refreshInterval: Double = 1.0 {
        didSet {
            guard !isLoadingPreferences else { return }
            onRefreshIntervalChanged?()
            UserDefaults.standard.set(refreshInterval, forKey: Pref.refreshInterval)
        }
    }

    @Published var topProcessCount: Int = 6 {
        didSet { UserDefaults.standard.set(topProcessCount, forKey: Pref.topProcessCount) }
    }

    @Published var showRemovableVolumes: Bool = true {
        didSet { UserDefaults.standard.set(showRemovableVolumes, forKey: Pref.showRemovableVolumes) }
    }

    @Published var persistHistoryEnabled: Bool = false {
        didSet { UserDefaults.standard.set(persistHistoryEnabled, forKey: Pref.persistHistoryEnabled) }
    }

    /// Writes the current readings to a JSON file for status-bar tools like
    /// SwiftBar and SketchyBar. Off by default: it puts a file in someone's home
    /// directory and writes on a timer, neither of which should follow from
    /// merely installing the app. See `SnapshotWriter`.
    /// A summary of last week, once on Monday morning. Off by default: an app
    /// should not start sending notifications because it was installed.
    @Published var weeklyDigestEnabled: Bool = false {
        didSet { UserDefaults.standard.set(weeklyDigestEnabled, forKey: Pref.weeklyDigestEnabled) }
    }

    /// When the weekly summary was last sent, so it goes out once a week even
    /// if the Mac was asleep on Monday.
    var weeklyDigestLastSent: Date? {
        get { UserDefaults.standard.object(forKey: "weeklyDigestLastSent") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "weeklyDigestLastSent") }
    }

    @Published var jsonSnapshotEnabled: Bool = false {
        didSet { UserDefaults.standard.set(jsonSnapshotEnabled, forKey: Pref.jsonSnapshotEnabled) }
    }

    @Published var publicIPEnabled: Bool = true {
        didSet {
            guard !isLoadingPreferences else { return }
            onPublicIPEnabledChanged?(publicIPEnabled)
            UserDefaults.standard.set(publicIPEnabled, forKey: Pref.publicIPEnabled)
        }
    }

    @Published var pingServer: MetricsEngine.PingServer = .apple {
        didSet {
            guard !isLoadingPreferences else { return }
            UserDefaults.standard.set(pingServer.rawValue, forKey: Pref.pingServer)
            onPingServerChanged?()
        }
    }

    @Published var appAppearance: AppAppearance = .system {
        didSet {
            guard !isLoadingPreferences else { return }
            UserDefaults.standard.set(appAppearance.rawValue, forKey: "appAppearance")
            applyAppearance()
        }
    }

    /// The colour theme, by `ThemeCatalog` id. An unknown stored id reads as the default.
    @Published var appTheme: String = ThemeCatalog.defaultID {
        didSet {
            guard !isLoadingPreferences else { return }
            UserDefaults.standard.set(appTheme, forKey: "appTheme")
            applyTheme()
            applyAppearance()
        }
    }

    /// The theme the app is actually drawn in.
    var activeTheme: ThemeDefinition { ThemeCatalog.theme(id: appTheme) }

    /// UI language override. Writes directly to the system `AppleLanguages`
    /// key (rather than a private pref key) since that's the mechanism that
    /// actually controls which .lproj macOS resolves at next launch — takes
    /// effect on relaunch only, never live.
    @Published var appLanguage: AppLanguage = .system {
        didSet {
            guard !isLoadingPreferences else { return }
            if appLanguage == .system {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([appLanguage.rawValue], forKey: "AppleLanguages")
            }
        }
    }

    /// Opt-in to receiving beta updates while running a stable build. Off by
    /// default so existing stable installs keep their current behaviour
    /// unchanged. Has no effect on an actual beta build, which is already on
    /// the beta channel via its Info.plist (see UpdateChecker.effectiveChannel).
    @Published var betaUpdatesOptIn: Bool = false {
        didSet { UserDefaults.standard.set(betaUpdatesOptIn, forKey: "betaUpdatesOptIn") }
    }

    // Single source of truth for all per-metric menu bar config.
    // CPU on/sparkline by default; all others off.
    @Published var menuBarConfig: [MenuBarMetric: MenuBarConfig] = {
        Dictionary(uniqueKeysWithValues: MenuBarMetric.allCases.map {
            ($0, MenuBarConfig(enabled: $0 == .cpu, style: .sparkline))
        })
    }()

    @Published var menuBarOrder: [MenuBarMetric] = MenuBarMetric.allCases {
        didSet { UserDefaults.standard.set(menuBarOrder.map(\.rawValue), forKey: "menuBarOrder") }
    }

    @Published var diskDisplayMode: MetricsEngine.DiskDisplayMode = .io {
        didSet { UserDefaults.standard.set(diskDisplayMode.rawValue, forKey: "diskDisplayMode") }
    }

    @Published var networkSparklineUpload: Bool = false {
        didSet { UserDefaults.standard.set(networkSparklineUpload, forKey: "networkSparklineUpload") }
    }

    @Published var diskSparklineWrite: Bool = false {
        didSet { UserDefaults.standard.set(diskSparklineWrite, forKey: "diskSparklineWrite") }
    }

    /// When on, the menu-bar value/sparkline for a metric is colored orange
    /// or red once its current value crosses that metric's alert threshold
    /// (see AlertService). Off by default so the menu bar stays unchanged
    /// for existing users.
    @Published var menuBarThresholdColor: Bool = false {
        didSet { UserDefaults.standard.set(menuBarThresholdColor, forKey: "menuBarThresholdColor") }
    }

    /// When on, all enabled menu-bar metrics are drawn into a single
    /// NSStatusItem (separated by a thin divider) instead of one status item
    /// per metric. Off by default so existing installs keep their current
    /// per-metric status items unchanged.
    @Published var combineMenuBarItems: Bool = false {
        didSet { UserDefaults.standard.set(combineMenuBarItems, forKey: "combineMenuBarItems") }
    }

    @Published var panelOrder: [MetricsEngine.Panel] = MetricsEngine.Panel.allCases {
        didSet { UserDefaults.standard.set(panelOrder.map(\.rawValue), forKey: Pref.panelOrder) }
    }

    @Published var hiddenPanels: Set<MetricsEngine.Panel> = [] {
        didSet { UserDefaults.standard.set(Array(hiddenPanels).map(\.rawValue), forKey: Pref.hiddenPanels) }
    }

    /// The dashboard-only tiles (Speed Test, Services, AI Usage, Ollama): which
    /// show and in what order. Kept apart from `panelOrder` on purpose: these are
    /// not `MetricsEngine.Panel`s, so they never reach the popover.
    @Published var dashboardTileOrder: [DashboardTile] = DashboardTile.allCases {
        didSet { UserDefaults.standard.set(dashboardTileOrder.map(\.rawValue), forKey: Pref.dashboardTileOrder) }
    }

    @Published var hiddenDashboardTiles: Set<DashboardTile> = [] {
        didSet { UserDefaults.standard.set(hiddenDashboardTiles.map(\.rawValue), forKey: Pref.hiddenDashboardTiles) }
    }

    var visibleDashboardTiles: [DashboardTile] {
        DashboardTileLayout.visible(order: dashboardTileOrder, hidden: hiddenDashboardTiles)
    }

    // MARK: - Menu bar config helpers

    func isEnabled(_ metric: MenuBarMetric) -> Bool { menuBarConfig[metric]?.enabled ?? false }
    /// Copilot has no history to draw, so it is always text.
    func styleFor(_ metric: MenuBarMetric) -> MenuBarStyle {
        metric == .copilot ? .text : (menuBarConfig[metric]?.style ?? .sparkline)
    }

    /// What the Copilot menu bar item shows: percent used, or credits left.
    @Published var copilotMenuBarMode: CopilotMenuBarMode = .percentUsed {
        didSet { UserDefaults.standard.set(copilotMenuBarMode.rawValue, forKey: "menuBarCopilotMode") }
    }

    func setEnabled(_ enabled: Bool, for metric: MenuBarMetric) {
        menuBarConfig[metric, default: MenuBarConfig(enabled: false, style: .sparkline)].enabled = enabled
        UserDefaults.standard.set(enabled, forKey: "extraBar.\(metric.rawValue.lowercased())")
    }
    func setStyle(_ style: MenuBarStyle, for metric: MenuBarMetric) {
        menuBarConfig[metric, default: MenuBarConfig(enabled: false, style: .sparkline)].style = style
        UserDefaults.standard.set(style.rawValue, forKey: "extraStyle.\(metric.rawValue.lowercased())")
    }

    // MARK: - Appearance

    func applyTheme() {
        ActiveTheme.definition = activeTheme
    }

    /// What the Appearance setting amounts to once the theme has had its say: a
    /// dark-only theme is always dark, whatever was chosen. The stored choice is
    /// left alone, so it applies again under a theme that has a light side.
    var effectiveAppearance: AppearanceChoice {
        let chosen: AppearanceChoice = switch appAppearance {
        case .system: .system
        case .light:  .light
        case .dark:   .dark
        }
        return activeTheme.effectiveAppearance(user: chosen)
    }

    func applyAppearance() {
        NSApp.appearance = switch effectiveAppearance {
        case .system: nil
        case .light:  NSAppearance(named: .aqua)
        case .dark:   NSAppearance(named: .darkAqua)
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch effectiveAppearance {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    // MARK: - Persistence

    private enum Pref {
        static let showInDock               = "showInDock"
        static let refreshInterval          = "refreshInterval"
        static let topProcessCount          = "topProcessCount"
        static let showRemovableVolumes     = "showRemovableVolumes"
        static let persistHistoryEnabled    = "persistHistoryEnabled"
        static let jsonSnapshotEnabled      = "jsonSnapshotEnabled"
        static let weeklyDigestEnabled      = "weeklyDigestEnabled"
        static let publicIPEnabled          = "publicIPEnabled"
        static let menuBarMetric            = "menuBarMetric"
        static let menuBarStyle             = "menuBarStyle"
        static let panelOrder               = "panelOrder"
        static let hiddenPanels             = "hiddenPanels"
        static let dashboardTileOrder       = "dashboard.tileOrder"
        static let hiddenDashboardTiles     = "dashboard.hiddenTiles"
        static let knownDashboardTiles      = "dashboard.knownTiles"
        static let pingServer               = "pingServer"
    }

    init() {
        loadPreferences()
    }

    private func loadPreferences() {
        isLoadingPreferences = true
        defer {
            isLoadingPreferences = false
            NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
            applyTheme()
            applyAppearance()
        }
        let ud = UserDefaults.standard
        func bool(_ k: String) -> Bool?   { ud.object(forKey: k) != nil ? ud.bool(forKey: k) : nil }
        func dbl(_ k: String)  -> Double? { ud.object(forKey: k) != nil ? ud.double(forKey: k) : nil }
        func int_(_ k: String) -> Int?    { ud.object(forKey: k) != nil ? ud.integer(forKey: k) : nil }

        if let v = bool(Pref.showInDock)               { showInDock = v }
        if let v = bool(Pref.publicIPEnabled)           { publicIPEnabled = v }
        if let v = bool(Pref.showRemovableVolumes)      { showRemovableVolumes = v }
        if let v = bool(Pref.persistHistoryEnabled)     { persistHistoryEnabled = v }
        if let v = bool(Pref.jsonSnapshotEnabled)       { jsonSnapshotEnabled = v }
        if let v = bool(Pref.weeklyDigestEnabled)       { weeklyDigestEnabled = v }
        if let v = dbl(Pref.refreshInterval)            { refreshInterval = v }
        if let v = int_(Pref.topProcessCount)           { topProcessCount = v }
        if let v = ud.string(forKey: Pref.pingServer)     { pingServer = MetricsEngine.PingServer(rawValue: v) ?? .apple }
        if let raw = ud.stringArray(forKey: "menuBarOrder") {
            let loaded = raw.compactMap { MenuBarMetric(rawValue: $0) }
            let missing = MenuBarMetric.allCases.filter { !loaded.contains($0) }
            menuBarOrder = loaded + missing
        }
        if let dm = MetricsEngine.DiskDisplayMode(rawValue: ud.string(forKey: "diskDisplayMode") ?? "") {
            diskDisplayMode = dm
        }
        // An unknown stored id reads as the default, so the picker highlights it.
        if let t = ud.string(forKey: "appTheme") { appTheme = ThemeCatalog.theme(id: t).id }
        if let a = AppAppearance(rawValue: ud.string(forKey: "appAppearance") ?? "") {
            appAppearance = a
        } else if AppearanceDefault.startsDark(hasStoredChoice: false, isExistingUser: OnboardingGate.isExistingUser) {
            // Stored now so the choice survives onboarding marking this person
            // as an existing user on the next launch.
            appAppearance = .dark
            ud.set(AppAppearance.dark.rawValue, forKey: "appAppearance")
        }
        // Derived from the existing AppleLanguages value (if any), not a
        // dedicated pref key — mirrors whatever is currently in effect.
        if let code = ud.stringArray(forKey: "AppleLanguages")?.first,
           let lang = AppLanguage(rawValue: code) {
            appLanguage = lang
        } else {
            appLanguage = .system
        }
        networkSparklineUpload = ud.bool(forKey: "networkSparklineUpload")
        diskSparklineWrite     = ud.bool(forKey: "diskSparklineWrite")
        menuBarThresholdColor  = ud.bool(forKey: "menuBarThresholdColor")
        combineMenuBarItems    = ud.bool(forKey: "combineMenuBarItems")
        betaUpdatesOptIn       = ud.bool(forKey: "betaUpdatesOptIn")

        if let raw = ud.stringArray(forKey: Pref.panelOrder) {
            let loaded = raw.compactMap { MetricsEngine.Panel(rawValue: $0) }
            let missing = MetricsEngine.Panel.allCases.filter { !loaded.contains($0) }
            panelOrder = loaded + missing
        }
        if let raw = ud.stringArray(forKey: Pref.hiddenPanels) {
            hiddenPanels = Set(raw.compactMap { MetricsEngine.Panel(rawValue: $0) })
        }
        if let raw = ud.stringArray(forKey: Pref.dashboardTileOrder) {
            dashboardTileOrder = DashboardTileLayout.order(fromStored: raw)
        }
        // Off-by-default tiles start hidden until the app has recorded them as known.
        hiddenDashboardTiles = DashboardTileLayout.hidden(
            storedHidden: ud.stringArray(forKey: Pref.hiddenDashboardTiles),
            knownTiles: ud.stringArray(forKey: Pref.knownDashboardTiles))
        ud.set(DashboardTile.allCases.map(\.rawValue), forKey: Pref.knownDashboardTiles)
        ud.set(hiddenDashboardTiles.map(\.rawValue), forKey: Pref.hiddenDashboardTiles)
        if let raw = ud.string(forKey: "menuBarCopilotMode"), let mode = CopilotMenuBarMode(rawValue: raw) {
            copilotMenuBarMode = mode
        }
        for metric in MenuBarMetric.allCases {
            let key = metric.rawValue.lowercased()
            let enabled = ud.object(forKey: "extraBar.\(key)") != nil ? ud.bool(forKey: "extraBar.\(key)") : (metric == .cpu)
            let style   = MenuBarStyle(rawValue: ud.string(forKey: "extraStyle.\(key)") ?? "") ?? .sparkline
            menuBarConfig[metric] = MenuBarConfig(enabled: enabled, style: style)
        }
    }
}
