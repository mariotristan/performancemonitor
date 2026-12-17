import SwiftUI
import ServiceManagement
import PerformanceAppCore

/// Cached "Launch at login" state.
///
/// `SMAppService.mainApp.status` is a *synchronous XPC round-trip to `smd`*.
/// The App's scene body observes the engine, so SwiftUI re-initialises the
/// `SettingsView` and `OnboardingView` structs on every metric tick — and a
/// `@State` default value expression is evaluated on each of those inits.
/// Reading the status there therefore blocked the main thread on XPC once a
/// second even with both windows closed. SwiftUI only ever *uses* the first
/// value anyway, so cache it; the setting can only change through the toggles
/// below, which keep the cache in step.
enum LaunchAtLoginStatus {
    private static var cached: Bool?

    /// Cheap cached read — safe to use as a `@State` default value.
    static var isEnabled: Bool { cached ?? refreshed() }

    /// Reads ServiceManagement for real and updates the cache.
    @discardableResult
    static func refreshed() -> Bool {
        let value = SMAppService.mainApp.status == .enabled
        cached = value
        return value
    }

    /// Records a state we just applied ourselves, avoiding a redundant XPC call.
    static func set(_ value: Bool) { cached = value }
}

struct SettingsView: View {
    // Plain let — no @ObservedObject. Each child tab observes the SettingsStore
    // directly (not the engine), so the TabView (and its tab-bar SF Symbol
    // icons) is never re-rendered by engine ticks — and, since settings only
    // change on user action, the tabs no longer redraw on every metrics tick at
    // all. Appearance / dock changes are handled by SettingsWindowModifier.
    let engine: MetricsEngine
    let updater: UpdateChecker
    @State private var launchAtLogin: Bool = LaunchAtLoginStatus.isEnabled
    // Held here, outside the themed content, so picking a theme does not forget
    // that the language was changed and hide the relaunch banner.
    @State private var initialAppLanguage: AppLanguage?

    var body: some View {
        TabView {
            GeneralTab(settings: engine.settings, launchAtLogin: $launchAtLogin,
                       initialAppLanguage: $initialAppLanguage)
                .tabItem { Label(String(localized: "General"), systemImage: "gearshape.fill") }

            MenuBarTab(settings: engine.settings)
                .tabItem { Label(String(localized: "Menu Bar"), systemImage: "menubar.rectangle") }

            MetricsTab(settings: engine.settings)
                .tabItem { Label(String(localized: "Metrics"), systemImage: "chart.bar.fill") }

            AlertsTab(alerts: engine.alerts)
                .tabItem { Label(String(localized: "Alerts"), systemImage: "bell.badge.fill") }

            PanelsTab(settings: engine.settings)
                .tabItem { Label(String(localized: "Panels"), systemImage: "square.grid.2x2") }

            HistoryTab(engine: engine, settings: engine.settings)
                .tabItem { Label(String(localized: "History"), systemImage: "clock.arrow.circlepath") }

            UpdatesTab(updater: updater, settings: engine.settings)
                .tabItem { Label(String(localized: "Updates"), systemImage: "arrow.down.circle.fill") }

            AboutTab(updater: updater)
                .tabItem { Label(String(localized: "About"), systemImage: "info.circle.fill") }
        }
        .frame(width: 560)
        .background(DS.Surface.background)
        .themed(engine.settings)
        .modifier(SettingsWindowModifier(settings: engine.settings))
        .transaction { $0.animation = nil }
    }
}

// Isolated observer for the two settings properties that affect window-level
// presentation. Keeps appearance and dock changes working without forcing
// the entire TabView to re-render on every metrics tick.
private struct SettingsWindowModifier: ViewModifier {
    @ObservedObject var settings: SettingsStore

    func body(content: Content) -> some View {
        content
            .background(WindowFocuser(settings: settings))
            .preferredColorScheme(settings.preferredColorScheme)
    }
}

// MARK: - Window focus helper

// Makes the Settings window key the moment it appears and resets the activation
// policy back to .accessory (for dock-hidden mode) when the window closes.
//
// The close observer is always registered and reads settings.showInDock live
// (rather than a value captured at makeNSView time), because makeNSView only
// runs once per window instance — if it only registered the observer when
// showInDock was false at first-open, toggling the setting later on the same
// window instance would leave the dock icon stuck.
private struct WindowFocuser: View {
    let settings: SettingsStore

    var body: some View {
        // Settings has no expensive content to unmount — the tabs deliberately
        // observe only the narrow stores they need, never the engine — so this
        // takes a constant binding and uses the accessor purely for its window
        // hooks and its observer bookkeeping (the hand-rolled version here
        // discarded its NotificationCenter token on every window open).
        WindowVisibilityAccessor(
            isVisible: .constant(true),
            configure: { window in
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            },
            onClose: { [weak settings] window in
                restoreAccessoryPolicyIfLastWindow(besides: window, settings: settings)
            }
        )
    }
}

// MARK: - General tab

private struct GeneralTab: View {
    @ObservedObject var settings: SettingsStore
    @Binding var launchAtLogin: Bool
    // Captured on first appearance so the relaunch banner shows only after
    // the user actually changes the language during this Settings visit —
    // not merely because a non-system language was already active.
    @Binding var initialAppLanguage: AppLanguage?

    var body: some View {
        VStack(spacing: 16) {
            SettingsSection(icon: "gearshape.fill", title: String(localized: "General"), color: DS.Ink.secondary) {
                SettingsRow(label: String(localized: "Refresh interval")) {
                    HStack(spacing: 8) {
                        Slider(value: $settings.refreshInterval, in: 0.5...5.0, step: 0.5)
                        Text(String(format: "%.1fs", settings.refreshInterval))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(DS.Ink.secondary)
                            .frame(width: 36)
                    }
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Appearance")) {
                    Picker("", selection: $settings.appAppearance) {
                        ForEach(AppAppearance.allCases) { a in
                            Text(a.displayName).tag(a)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                    .disabled(settings.activeTheme.isDarkOnly)
                }
                if settings.activeTheme.isDarkOnly {
                    Text(String(localized: "Set by the theme"))
                        .font(.caption)
                        .foregroundStyle(DS.Ink.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Language")) {
                    Picker("", selection: $settings.appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 160)
                }
                if let initial = initialAppLanguage, settings.appLanguage != initial {
                    HStack(spacing: 8) {
                        Text(String(localized: "Takes effect after relaunch"))
                            .font(.caption2)
                            .foregroundStyle(DS.Ink.secondary)
                        Spacer()
                        Button(String(localized: "Relaunch Now")) { relaunchApp() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(.top, 2)
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Show in Dock")) {
                    Toggle("", isOn: $settings.showInDock).labelsHidden()
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Launch at login")) {
                    Toggle("", isOn: $launchAtLogin)
                        .labelsHidden()
                        .onChange(of: launchAtLogin) { _, newValue in
                            do {
                                if newValue { try SMAppService.mainApp.register() }
                                else { try SMAppService.mainApp.unregister() }
                                LaunchAtLoginStatus.set(newValue)
                            } catch {
                                launchAtLogin = LaunchAtLoginStatus.refreshed()
                            }
                        }
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Open / close popover")) {
                    Text(ExtraMenuBarController.shortcutDisplay)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(DS.Ink.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Crash Reports")) {
                    Button(String(localized: "Open Crash Reports Folder")) {
                        let dir = CrashReporter.reportsDirectory
                        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(dir)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            SettingsSection(icon: "paintpalette.fill", title: String(localized: "Theme"), color: DS.Accent.memory) {
                ThemePicker(settings: settings)
            }

            SettingsSection(icon: "list.number", title: String(localized: "Processes"), color: DS.Accent.cpu) {
                SettingsRow(label: String(localized: "Top processes shown")) {
                    Stepper(value: $settings.topProcessCount, in: 3...15) {
                        Text("\(settings.topProcessCount)")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                    }
                }
            }
        }
        .padding(16)
        .transaction { $0.animation = nil }
        .onAppear {
            if initialAppLanguage == nil { initialAppLanguage = settings.appLanguage }
        }
    }

    /// Relaunches the app so a language change (which macOS only picks up
    /// from AppleLanguages at process start) takes effect. Launches a fresh
    /// instance of the same bundle, then quits this one — NSWorkspace's
    /// openApplication is the modern, sandbox-safe replacement for spawning
    /// the executable directly via Process/NSTask.
    private func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { _, _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSApp.terminate(nil)
        }
    }
}

// MARK: - Menu Bar tab

private struct MenuBarTab: View {
    @ObservedObject var settings: SettingsStore
    @State private var dragging:    MenuBarMetric? = nil
    @State private var dragY:       CGFloat = 0
    @State private var dragSrc:     Int = 0
    @State private var dragDst:     Int = 0
    @State private var grabOffset:  CGFloat = 0  // mouse Y within the grabbed row at drag start

    private let rowH: CGFloat = 50

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(DS.Accent.disk.opacity(0.18))
                        .frame(width: 28, height: 28)
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.Accent.disk)
                }
                .transaction { $0.animation = nil }
                Text(String(localized: "Menu Bar Icons")).font(.headline)
            }

            Text(String(localized: "Drag the handle to reorder. The topmost enabled icon appears rightmost in the menu bar."))
                .font(.caption)
                .foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)

            SettingsRow(label: String(localized: "Colour when above alert threshold")) {
                Toggle("", isOn: $settings.menuBarThresholdColor).labelsHidden()
            }

            SettingsRow(label: String(localized: "Combine into one menu bar item")) {
                Toggle("", isOn: $settings.combineMenuBarItems).labelsHidden()
            }
            Text(String(localized: "Show every enabled metric in a single menu bar icon instead of one icon per metric."))
                .font(.caption)
                .foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Surface.card)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).strokeBorder(DS.hairline, lineWidth: 1))
                ForEach(Array(settings.menuBarOrder.enumerated()), id: \.element) { i, metric in
                    let isMe = dragging == metric
                    HStack(spacing: 0) {
                        dragHandle(for: metric, at: i)
                        MenuBarMetricRow(metric: metric, settings: settings)
                    }
                    .frame(maxWidth: .infinity, minHeight: rowH, maxHeight: rowH)
                    .background(isMe ? DS.Ink.primary.opacity(0.07) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 8)
                    .scaleEffect(isMe ? 1.015 : 1, anchor: .center)
                    .shadow(color: isMe ? .black.opacity(0.18) : .clear, radius: 6, y: 3)
                    .zIndex(isMe ? 1 : 0)
                    .offset(y: rowY(index: i, metric: metric))
                    .animation(isMe ? nil : .interactiveSpring(response: 0.28, dampingFraction: 0.78),
                               value: dragDst)
                    .accessibilityAction(named: Text(String(localized: "Move Up"))) {
                        var order = settings.menuBarOrder
                        order.moveUp(at: i)
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            settings.menuBarOrder = order
                        }
                    }
                    .accessibilityAction(named: Text(String(localized: "Move Down"))) {
                        var order = settings.menuBarOrder
                        order.moveDown(at: i)
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            settings.menuBarOrder = order
                        }
                    }
                }
            }
            .coordinateSpace(name: "menuBarList")
            .frame(maxWidth: .infinity)
            .frame(height: rowH * CGFloat(settings.menuBarOrder.count))

            Text(String(localized: "GitHub Copilot is the one icon that uses the network: while it is on, the app asks GitHub for your credits every 15 minutes, even with the dashboard closed."))
                .font(.caption)
                .foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .transaction { $0.animation = nil }
    }

    @ViewBuilder
    private func dragHandle(for metric: MenuBarMetric, at i: Int) -> some View {
        Image(systemName: "line.3.horizontal")
            .foregroundStyle(DS.Ink.tertiary)
            .font(.system(size: 12))
            .frame(width: 28, height: rowH)
            .contentShape(Rectangle())
            .onHover { over in over ? NSCursor.openHand.push() : NSCursor.pop() }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named("menuBarList"))
                    .onChanged { v in
                        if dragging == nil {
                            dragging    = metric
                            dragSrc     = i
                            dragDst     = i
                            // Record where within the row the grab started so the
                            // item stays anchored to the grab point as it moves.
                            grabOffset  = v.startLocation.y - CGFloat(i) * rowH
                        }
                        // Position item so grab point stays under the mouse.
                        dragY = v.location.y - grabOffset - CGFloat(dragSrc) * rowH
                        // Slot = whichever row the mouse is currently over.
                        let nd = max(0, min(settings.menuBarOrder.count - 1,
                                           Int(v.location.y / rowH)))
                        if nd != dragDst {
                            withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.78)) {
                                dragDst = nd
                            }
                        }
                    }
                    .onEnded { _ in
                        var order = settings.menuBarOrder
                        order.move(fromOffsets: IndexSet(integer: dragSrc),
                                   toOffset: dragDst > dragSrc ? dragDst + 1 : dragDst)
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            settings.menuBarOrder = order
                            dragging = nil
                            dragY    = 0
                        }
                    }
            )
    }

    private func rowY(index i: Int, metric: MenuBarMetric) -> CGFloat {
        if dragging == metric { return CGFloat(dragSrc) * rowH + dragY }
        return CGFloat(i) * rowH + rowShift(i)
    }

    private func rowShift(_ i: Int) -> CGFloat {
        guard dragging != nil, i != dragSrc else { return 0 }
        if dragSrc < dragDst { return (i > dragSrc && i <= dragDst) ? -rowH : 0 }
        return (i >= dragDst && i < dragSrc) ? rowH : 0
    }
}

private struct MenuBarMetricRow: View {
    let metric: MenuBarMetric
    @ObservedObject var settings: SettingsStore

    private var enabled: Binding<Bool> {
        Binding(get: { settings.isEnabled(metric) },
                set: { settings.setEnabled($0, for: metric) })
    }

    private var style: Binding<MenuBarStyle> {
        Binding(get: { settings.styleFor(metric) },
                set: { settings.setStyle($0, for: metric) })
    }

    /// Copilot can only be shown once the dashboard's AI Usage tile has a token.
    @State private var hasCopilotToken = false
    private var needsToken: Bool { metric == .copilot && !hasCopilotToken }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(metric.color.opacity(0.15))
                    .frame(width: 26, height: 26)
                Image(systemName: metric.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(metric.color)
                    .symbolEffectsRemoved()
            }
            .transaction { $0.animation = nil }
            Text(metric.displayName).font(.callout)
            Spacer()
            if needsToken {
                Text(String(localized: "Add a GitHub token in the dashboard's AI Usage tile"))
                    .font(.caption2).foregroundStyle(DS.Ink.secondary)
                    .multilineTextAlignment(.trailing).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if enabled.wrappedValue {
                if metric == .copilot {
                    Picker("", selection: $settings.copilotMenuBarMode) {
                        Text(String(localized: "% used")).tag(CopilotMenuBarMode.percentUsed)
                        Text(String(localized: "Left")).tag(CopilotMenuBarMode.creditsLeft)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 110)
                }
                // Disk: IO vs Space toggle
                if metric == .disk {
                    Picker("", selection: $settings.diskDisplayMode) {
                        Text(String(localized: "IO")).tag(MetricsEngine.DiskDisplayMode.io)
                        Text(String(localized: "Space")).tag(MetricsEngine.DiskDisplayMode.space)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 80)
                }

                // Sparkline metric picker — which series drives the graph
                if style.wrappedValue == .sparkline {
                    if metric == .network {
                        Picker("", selection: $settings.networkSparklineUpload) {
                            Text("↓").tag(false)
                            Text("↑").tag(true)
                        }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 52)
                    } else if metric == .disk && settings.diskDisplayMode == .io {
                        Picker("", selection: $settings.diskSparklineWrite) {
                            Text("R").tag(false)
                            Text("W").tag(true)
                        }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 52)
                    }
                }

                // Style picker — hidden for disk+space and Copilot (always text)
                if !(metric == .disk && settings.diskDisplayMode == .space) && metric != .copilot {
                    Picker("", selection: style) {
                        Text(String(localized: "Text")).tag(MenuBarStyle.text)
                        Text(String(localized: "Graph")).tag(MenuBarStyle.sparkline)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 100)
                }
            }
            Toggle("", isOn: enabled).labelsHidden().disabled(needsToken)
        }
        .onAppear {
            if metric == .copilot { hasCopilotToken = KeychainStore(account: AIUsageMonitor.tokenAccount).read() != nil }
        }
    }
}

// MARK: - Updates tab

private struct UpdatesTab: View {
    @ObservedObject var updater: UpdateChecker
    @ObservedObject var settings: SettingsStore

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    var body: some View {
        VStack(spacing: 16) {
            if !updater.notificationsEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "bell.slash.fill").foregroundStyle(DS.Severity.elevated)
                        Text(String(localized: "Update notifications are disabled. Enable them in System Settings → Notifications → Performance Monitor."))
                            .font(.caption).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Spacer()
                        Button(String(localized: "Open Settings")) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.notifications")!)
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .padding(10)
                .background(DS.Severity.elevated.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.Severity.elevated.opacity(0.3), lineWidth: 1))
            }

            SettingsSection(icon: "arrow.down.circle.fill", title: String(localized: "Updates"), color: DS.Accent.cpu) {
                SettingsRow(label: String(localized: "Current version")) {
                    HStack(spacing: 6) {
                        Text(updater.currentVersion)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(DS.Ink.secondary)
                        if updater.isBetaChannel {
                            Text(String(localized: "Beta channel"))
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(DS.Severity.elevated.opacity(0.16), in: Capsule())
                                .foregroundStyle(DS.Severity.elevated)
                        }
                    }
                }
                SettingsDivider()
                statusContent
                // The opt-in only makes sense on a stable build — an actual
                // beta build is already on the beta channel via its
                // Info.plist and shows the "Beta channel" badge above instead.
                if updater.channel != .beta {
                    SettingsDivider()
                    SettingsRow(label: String(localized: "Also receive beta updates")) {
                        Toggle("", isOn: $settings.betaUpdatesOptIn).labelsHidden()
                    }
                    Text(String(localized: "Beta updates arrive sooner but are tested less."))
                        .font(.caption2).foregroundStyle(DS.Ink.secondary).padding(.top, 2)
                        .fixedSize(horizontal: false, vertical: true)
                    switchToStableBlock
                }
                // Shown whenever this run is effectively on the beta channel
                // — an actual beta build, or a stable build with the opt-in
                // above enabled — since beta users are exactly the ones who
                // need an easy way to report problems.
                if updater.isBetaChannel {
                    betaWarning
                }
            }
        }
        .padding(16)
        .task { await updater.refreshNotificationStatus() }
    }

    private var betaWarning: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(DS.Ink.secondary)
                Text(String(localized: "Beta versions may contain bugs or unfinished features."))
                    .font(.caption2)
                    .foregroundStyle(DS.Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(String(localized: "Report a problem")) {
                NSWorkspace.shared.open(URL(string: "https://github.com/mariotristan/performancemonitor/issues")!)
            }
            .buttonStyle(.link)
            .font(.caption2)
        }
        .padding(.top, 2)
    }

    /// Shown right under the opt-in toggle whenever it's off (whether the
    /// user just switched it off, or it was already off when the tab opened
    /// — e.g. after a restart) while the running version is a pre-release on
    /// an otherwise-stable build. Offers one click back onto stable using the
    /// same download/verify/install chain as a normal update.
    @ViewBuilder private var switchToStableBlock: some View {
        if updater.canSwitchToLatestStable && !settings.betaUpdatesOptIn {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .foregroundStyle(DS.Accent.cpu)
                    Text(String(format: String(localized: "You're currently on a beta version (%@). You can switch back to the latest stable release now."), updater.currentVersion))
                        .font(.caption)
                        .foregroundStyle(DS.Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch updater.state {
                case .downloading:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(String(localized: "Downloading…")).font(.caption2).foregroundStyle(DS.Ink.secondary)
                        Spacer()
                    }
                case .installing:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(String(localized: "Installing — app will restart shortly…")).font(.caption2).foregroundStyle(DS.Ink.secondary)
                        Spacer()
                    }
                case .error(let message):
                    VStack(alignment: .leading, spacing: 4) {
                        Text(message).font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Spacer()
                            Button(String(localized: "Switch to Stable Now")) { updater.switchToLatestStable() }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                default:
                    HStack {
                        Spacer()
                        Button(String(localized: "Switch to Stable Now")) { updater.switchToLatestStable() }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                    }
                }
                Text(String(localized: "Your settings will be kept."))
                    .font(.caption2).foregroundStyle(DS.Ink.tertiary)
            }
            .padding(10)
            .background(DS.Accent.cpu.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.Accent.cpu.opacity(0.3), lineWidth: 1))
            .padding(.top, 2)
        }
    }

    @ViewBuilder private var statusContent: some View {
        switch updater.state {
        case .idle:
            SettingsRow(label: "") { checkNowButton }

        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(String(localized: "Checking for updates…")).font(.callout).foregroundStyle(DS.Ink.secondary)
                Spacer()
            }.padding(.vertical, 3)

        case .upToDate:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.Severity.good)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "You're up to date")).font(.callout)
                    if let date = updater.lastChecked {
                        Text(String(format: String(localized: "Checked %@"), Self.relativeFormatter.localizedString(for: date, relativeTo: Date())))
                            .font(.caption2).foregroundStyle(DS.Ink.tertiary)
                    }
                }
                Spacer()
                checkNowButton
            }.padding(.vertical, 3)
            SettingsDivider()
            snoozePicker

        case .available(let version, let url):
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(DS.Accent.cpu)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: String(localized: "v%@ is available"), version)).font(.callout)
                    Text(String(localized: "The app will quit and relaunch after installing."))
                        .font(.caption2).foregroundStyle(DS.Ink.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(String(localized: "Update Now")) { updater.downloadAndInstall(from: url) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }.padding(.vertical, 3)
            SettingsDivider()
            snoozePicker

        case .downloading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(String(localized: "Downloading…")).font(.callout).foregroundStyle(DS.Ink.secondary)
                Spacer()
            }.padding(.vertical, 3)

        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(String(localized: "Installing — app will restart shortly…")).font(.callout).foregroundStyle(DS.Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }.padding(.vertical, 3)

        case .error(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.Severity.elevated)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message).font(.callout).foregroundStyle(DS.Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(String(localized: "Try Again")) { updater.checkForUpdates() }
                        .buttonStyle(.bordered).controlSize(.small)
                }
                Spacer()
            }.padding(.vertical, 3)
        }
    }

    private var checkNowButton: some View {
        Button(String(localized: "Check Now")) { updater.checkForUpdates() }
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    private var snoozePicker: some View {
        SettingsRow(label: String(localized: "Remind me later after")) {
            Picker("", selection: $updater.snoozeDays) {
                Text(String(localized: "1 day")).tag(1)
                Text(String(localized: "3 days")).tag(3)
                Text(String(localized: "7 days")).tag(7)
                Text(String(localized: "14 days")).tag(14)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 100)
        }
    }
}

// MARK: - About tab

private struct AboutTab: View {
    @ObservedObject var updater: UpdateChecker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 16) {
            header

            SettingsSection(icon: "link", title: String(localized: "Links"), color: DS.Accent.cpu) {
                linkRow(String(localized: "Website"), systemImage: "globe",
                        url: "https://mariotristan.github.io/performancemonitor/")
                SettingsDivider()
                linkRow(String(localized: "GitHub (Source Code)"), systemImage: "chevron.left.forwardslash.chevron.right",
                        url: "https://github.com/mariotristan/performancemonitor")
                SettingsDivider()
                linkRow(String(localized: "Report a Problem"), systemImage: "exclamationmark.bubble",
                        url: "https://github.com/mariotristan/performancemonitor/issues")
            }

            SettingsSection(icon: "sparkles", title: String(localized: "Getting started"), color: DS.Accent.gpu) {
                SettingsRow(label: String(localized: "Show the welcome tour again")) {
                    Button(String(localized: "Show Tour")) {
                        openWindow(id: "onboarding")
                    }
                }
            }

            footer
        }
        .padding(16)
        .transaction { $0.animation = nil }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            Text(String(localized: "Performance Monitor"))
                .font(.title3.weight(.semibold))
            HStack(spacing: 6) {
                Text(String(format: String(localized: "Version %@"), updater.currentVersion))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(DS.Ink.secondary)
                if updater.isBetaChannel {
                    Text(String(localized: "Beta"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DS.Severity.elevated.opacity(0.16), in: Capsule())
                        .foregroundStyle(DS.Severity.elevated)
                }
            }
            Text(String(localized: "A lightweight, open-source system monitor for your Mac's menu bar."))
                .font(.caption)
                .foregroundStyle(DS.Ink.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 2)
        }
    }

    private func linkRow(_ label: String, systemImage: String, url: String) -> some View {
        SettingsRow(label: "") {
            Button {
                NSWorkspace.shared.open(URL(string: url)!)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: systemImage)
                    Text(label)
                }
            }
            .buttonStyle(.link)
            .font(.callout)
        }
    }

    private var footer: some View {
        Button(String(localized: "MIT Licensed")) {
            NSWorkspace.shared.open(URL(string: "https://github.com/mariotristan/performancemonitor/blob/main/LICENSE")!)
        }
        .buttonStyle(.link)
        .font(.caption2)
        .foregroundStyle(DS.Ink.secondary)
    }
}

// MARK: - Metrics tab

private struct MetricsTab: View {
    @ObservedObject var settings: SettingsStore

    var body: some View {
        VStack(spacing: 16) {
            SettingsSection(icon: "internaldrive", title: String(localized: "Disk"), color: DS.Accent.disk) {
                SettingsRow(label: String(localized: "Show removable volumes")) {
                    Toggle("", isOn: $settings.showRemovableVolumes).labelsHidden()
                }
            }

            SettingsSection(icon: "network", title: String(localized: "Network"), color: DS.Severity.good) {
                SettingsRow(label: String(localized: "Show public IP")) {
                    Toggle("", isOn: $settings.publicIPEnabled).labelsHidden()
                }
                if settings.publicIPEnabled {
                    Text(String(localized: "Fetches from api.ipify.org over HTTPS every 5 min."))
                        .font(.caption2).foregroundStyle(DS.Ink.secondary).padding(.top, 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Ping server")) {
                    Picker("", selection: $settings.pingServer) {
                        ForEach(MetricsEngine.PingServer.allCases) { server in
                            Text(server.displayName).tag(server)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }
            }
        }
        .padding(16)
        .transaction { $0.animation = nil }
    }
}

// MARK: - Alerts tab

private struct AlertsTab: View {
    @ObservedObject var alerts: AlertService

    private func overviewWarning(_ topic: SystemFinding.Topic, label: String) -> some View {
        SettingsRow(label: label) {
            Toggle(label, isOn: Binding(
                get: { !alerts.disabledOverviewTopics.contains(topic) },
                set: { enabled in
                    if enabled { alerts.disabledOverviewTopics.remove(topic) }
                    else { alerts.disabledOverviewTopics.insert(topic) }
                }
            )).labelsHidden()
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SettingsSection(icon: "exclamationmark.triangle.fill", title: String(localized: "Overview warnings"), color: DS.Severity.elevated) {
                    SettingsRow(label: String(localized: "Enable all alerts")) {
                        Toggle(String(localized: "Enable all alerts"), isOn: $alerts.allAlertsEnabled).labelsHidden()
                    }
                    Text(String(localized: "Turn off to silence overview warnings, threshold colours, and notification alerts. Individual choices are preserved."))
                        .font(.caption2).foregroundStyle(DS.Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // Everything below the master switch is governed by it, so
                    // it is hidden while it is off rather than left looking live
                    // but doing nothing. The same thing every other dependent
                    // control in this tab does, and the stored choices survive:
                    // they come back exactly as they were when it goes on again.
                    if alerts.allAlertsEnabled {
                        SettingsDivider()
                        SettingsRow(label: String(localized: "Show overview warnings")) {
                            Toggle(String(localized: "Show overview warnings"), isOn: $alerts.overviewWarningsEnabled).labelsHidden()
                        }
                        if alerts.overviewWarningsEnabled {
                            SettingsDivider()
                            overviewWarning(.cpu, label: String(localized: "CPU"))
                            overviewWarning(.memory, label: String(localized: "Memory"))
                            overviewWarning(.disk, label: String(localized: "Disk"))
                            overviewWarning(.thermal, label: String(localized: "Thermal pressure"))
                        }
                        Text(String(localized: "Controls warnings in the overview. Notification alerts are configured separately below."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if alerts.allAlertsEnabled {
                    SettingsSection(icon: "bell.badge.fill", title: String(localized: "Alerts"), color: DS.Severity.elevated) {
                        SettingsRow(label: String(localized: "Enable notifications")) {
                            Toggle("", isOn: $alerts.alertsEnabled).labelsHidden()
                        }
                        if alerts.alertsEnabled {
                            SettingsDivider()
                            AlertMetricRow(
                                icon: "cpu", label: String(localized: "CPU above"),
                                color: MetricTheme.cpu,
                                enabled: $alerts.cpuEnabled,
                                value: $alerts.cpuThreshold,
                                range: 50...100, step: 5, format: "%.0f%%"
                            )
                            SettingsDivider()
                            AlertMetricRow(
                                icon: "memorychip", label: String(localized: "Memory above"),
                                color: MetricTheme.memory,
                                enabled: $alerts.memoryEnabled,
                                value: $alerts.memoryThresholdPercent,
                                range: 50...100, step: 5, format: "%.0f%%"
                            )
                            SettingsDivider()
                            AlertMetricRow(
                                icon: "internaldrive", label: String(localized: "Disk free below"),
                                color: MetricTheme.disk,
                                enabled: $alerts.diskEnabled,
                                value: $alerts.diskFreeThresholdGB,
                                range: 1...50, step: 1, format: "%.0f GB"
                            )
                            SettingsDivider()
                            AlertMetricRow(
                                icon: "cube.transparent", label: String(localized: "GPU above"),
                                color: DS.Accent.gpu,
                                enabled: $alerts.gpuEnabled,
                                value: $alerts.gpuThreshold,
                                range: 50...100, step: 5, format: "%.0f%%"
                            )
                            SettingsDivider()
                            SettingsRow(label: String(localized: "Thermal pressure")) {
                                Toggle("", isOn: $alerts.thermalEnabled).labelsHidden()
                            }
                            SettingsDivider()
                            SettingsRow(label: String(localized: "Alert after exceeded for")) {
                                Picker("", selection: $alerts.alertSustainSeconds) {
                                    Text(String(localized: "Off")).tag(0.0)
                                    Text("10s").tag(10.0)
                                    Text("30s").tag(30.0)
                                    Text(String(localized: "1 min")).tag(60.0)
                                    Text(String(localized: "2 min")).tag(120.0)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: 100)
                            }
                            Text(String(localized: "Applies to CPU, GPU and memory. Disk space and thermal alerts always fire immediately."))
                                .font(.caption2).foregroundStyle(DS.Ink.secondary).padding(.top, 2)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(String(localized: "Thermal alerts fire on Serious or Critical. All alerts are rate-limited to once per 5 min."))
                                .font(.caption2).foregroundStyle(DS.Ink.secondary).padding(.top, 4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    SettingsSection(icon: "cloud.bolt.fill", title: String(localized: "Dashboard tile alerts"), color: DS.Accent.gpu) {
                        SettingsRow(label: String(localized: "Cloud service outages")) {
                            Toggle("", isOn: $alerts.serviceOutageAlerts).labelsHidden()
                        }
                        Text(String(localized: "Notifies when GitHub, Azure, AWS or Google Cloud reports a problem or an outage. Keeps checking in the background, every 5 minutes, even with the dashboard closed."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        SettingsDivider()
                        SettingsRow(label: String(localized: "Copilot credits running low")) {
                            Toggle("", isOn: $alerts.copilotCreditAlerts).labelsHidden()
                        }
                        if alerts.copilotCreditAlerts {
                            SettingsRow(label: String(localized: "Notify at")) {
                                Picker("", selection: $alerts.copilotAlertThresholdPercent) {
                                    ForEach([50, 70, 80, 90, 95, 100], id: \.self) { Text("\($0)%").tag($0) }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: 100)
                            }
                        }
                        Text(String(localized: "Notifies once per month when the share of your Copilot credits used reaches this. Needs the GitHub token from the AI Usage tile. Keeps checking in the background, every 10 minutes, even with the dashboard closed."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        SettingsDivider()
                        SettingsRow(label: String(localized: "Ollama stops running")) {
                            Toggle("", isOn: $alerts.ollamaStoppedAlerts).labelsHidden()
                        }
                        Text(String(localized: "Notifies when a local Ollama server that was running stops answering. Keeps checking in the background, every 30 seconds, even with the dashboard closed."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        SettingsDivider()
                        SettingsRow(label: String(localized: "Home server disk almost full")) {
                            Toggle("", isOn: $alerts.homeServerDiskAlerts).labelsHidden()
                        }
                        if alerts.homeServerDiskAlerts {
                            SettingsRow(label: String(localized: "Also warn at 85%")) {
                                Toggle("", isOn: $alerts.homeServerDiskWarningAlerts).labelsHidden()
                            }
                        }
                        Text(String(localized: "Notifies when a disk on one of your home servers reaches 95% full, and again only after it has dropped below 92%. Disks you hid in the tile's settings are ignored. Connects to the servers you set up over SSH in the background, every 30 seconds, even with the dashboard closed."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        SettingsDivider()
                        SettingsRow(label: String(localized: "Home server container problems")) {
                            Toggle("", isOn: $alerts.homeServerContainerAlerts).labelsHidden()
                        }
                        Text(String(localized: "Notifies when a container is restarting, unhealthy or has exited, for two checks in a row. Containers that had already exited when checking began are ignored. Connects over SSH in the background, every 30 seconds, even with the dashboard closed."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        SettingsDivider()
                        SettingsRow(label: String(localized: "Home server stops answering")) {
                            Toggle("", isOn: $alerts.homeServerUnreachableAlerts).labelsHidden()
                        }
                        Text(String(localized: "Notifies after three failed checks in a row, and again when the server answers. Connects over SSH in the background, every 30 seconds, even with the dashboard closed."))
                            .font(.caption2).foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
        }
        .frame(height: 600)
        .transaction { $0.animation = nil }
    }
}


// MARK: - Panels tab

private struct PanelsTab: View {
    @ObservedObject var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Drag cards to reorder. Tap the eye to show or hide."))
                .font(.caption).foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)

            PanelGridPreview(
                panelOrder: $settings.panelOrder,
                hiddenPanels: $settings.hiddenPanels
            )

            Text(String(localized: "Dashboard-only tiles"))
                .font(.caption.weight(.semibold)).foregroundStyle(DS.Ink.secondary)
                .padding(.horizontal, 2).padding(.top, 8)
            Text(String(localized: "These appear after your panels, on the dashboard only. A hidden tile does not run or ask the network for anything."))
                .font(.caption).foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)

            DashboardTileList(order: $settings.dashboardTileOrder, hidden: $settings.hiddenDashboardTiles)
        }
        .padding(16)
        .transaction { $0.animation = nil }
    }
}

/// The dashboard-only tiles as two-per-row cards, in the same style as the
/// panel grid above: drag to reorder, the eye shows or hides.
private struct DashboardTileList: View {
    @Binding var order:  [DashboardTile]
    @Binding var hidden: Set<DashboardTile>

    var body: some View {
        let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(order) { tile in card(tile) }
        }
    }

    private func card(_ tile: DashboardTile) -> some View {
        let isHidden = hidden.contains(tile)
        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 5) {
                Image(systemName: tile.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isHidden ? .secondary : tile.color)
                    .symbolEffectsRemoved()
                Text(tile.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isHidden ? .tertiary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(isHidden ? DS.Ink.primary.opacity(0.04) : tile.color.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(tile.color.opacity(isHidden ? 0.1 : 0.3), lineWidth: 1))
            .opacity(isHidden ? 0.45 : 1)

            Button {
                if isHidden { hidden.remove(tile) } else { hidden.insert(tile) }
            } label: {
                Image(systemName: isHidden ? "eye.slash" : "eye")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(DS.Ink.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isHidden ? String(localized: "Show") : String(localized: "Hide"))
        }
        .draggable(tile)
        .dropDestination(for: DashboardTile.self) { dropped, _ in
            guard let source = dropped.first, source != tile,
                  let from = order.firstIndex(of: source),
                  let to = order.firstIndex(of: tile) else { return false }
            var next = order
            next.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { order = next }
            return true
        }
        .accessibilityAction(named: Text(String(localized: "Move Earlier"))) {
            guard let idx = order.firstIndex(of: tile) else { return }
            var next = order; next.moveUp(at: idx); order = next
        }
        .accessibilityAction(named: Text(String(localized: "Move Later"))) {
            guard let idx = order.firstIndex(of: tile) else { return }
            var next = order; next.moveDown(at: idx); order = next
        }
    }
}

private struct PanelGridPreview: View {
    @Binding var panelOrder:   [MetricsEngine.Panel]
    @Binding var hiddenPanels: Set<MetricsEngine.Panel>
    @State private var dragTarget: MetricsEngine.Panel? = nil
    @State private var clearTask:  Task<Void, Never>? = nil

    private var rows: [MetricsEngine.PanelRow] { MetricsEngine.panelLayout(panelOrder) }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(rows) { row in
                if let full = row.full {
                    card(full, fullWidth: true)
                } else {
                    HStack(spacing: 6) {
                        if let a = row.first  { card(a, fullWidth: false) }
                        if let b = row.second { card(b, fullWidth: false) }
                        else                  { Color.clear.frame(height: 58) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ panel: MetricsEngine.Panel, fullWidth: Bool) -> some View {
        PanelMiniCard(
            panel: panel, fullWidth: fullWidth,
            hidden: hiddenPanels.contains(panel),
            isTarget: dragTarget == panel,
            panelOrder: $panelOrder, hiddenPanels: $hiddenPanels
        ) { over in
            if over {
                // Cancel any pending clear so transitioning between cards is seamless
                clearTask?.cancel()
                clearTask = nil
                withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.78)) {
                    dragTarget = panel
                }
            } else {
                // Delay the clear so the next card's entry can cancel it first,
                // preventing a one-frame flicker as the drag crosses card boundaries.
                clearTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    guard !Task.isCancelled else { return }
                    withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.78)) {
                        if dragTarget == panel { dragTarget = nil }
                    }
                }
            }
        }
    }
}

private struct PanelMiniCard: View {
    let panel:      MetricsEngine.Panel
    let fullWidth:  Bool
    let hidden:     Bool
    let isTarget:   Bool
    @Binding var panelOrder:   [MetricsEngine.Panel]
    @Binding var hiddenPanels: Set<MetricsEngine.Panel>
    let onTargeted: (Bool) -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 5) {
                Image(systemName: panel.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(hidden ? .secondary : panel.color)
                    .symbolEffectsRemoved()
                Text(panel.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(hidden ? .tertiary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isTarget ? panel.color.opacity(0.25) :
                          hidden ? DS.Ink.primary.opacity(0.04) : panel.color.opacity(0.1))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isTarget ? panel.color :
                                  panel.color.opacity(hidden ? 0.1 : 0.3), lineWidth: isTarget ? 2 : 1)
            )
            .opacity(hidden ? 0.45 : 1)
            .scaleEffect(isTarget ? 1.04 : 1, anchor: .center)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.78), value: isTarget)

            Button {
                if hidden { hiddenPanels.remove(panel) } else { hiddenPanels.insert(panel) }
            } label: {
                Image(systemName: hidden ? "eye.slash" : "eye")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(DS.Ink.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .draggable(panel)
        .dropDestination(for: MetricsEngine.Panel.self) { dropped, _ in
            guard let source = dropped.first, source != panel,
                  let from = panelOrder.firstIndex(of: source),
                  let to   = panelOrder.firstIndex(of: panel) else { return false }
            var order = panelOrder
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { panelOrder = order }
            return true
        } isTargeted: { onTargeted($0) }
        .accessibilityAction(named: Text(String(localized: "Move Earlier"))) {
            guard let idx = panelOrder.firstIndex(of: panel) else { return }
            var order = panelOrder
            order.moveUp(at: idx)
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { panelOrder = order }
        }
        .accessibilityAction(named: Text(String(localized: "Move Later"))) {
            guard let idx = panelOrder.firstIndex(of: panel) else { return }
            var order = panelOrder
            order.moveDown(at: idx)
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { panelOrder = order }
        }
    }
}


// MARK: - History tab

private struct HistoryTab: View {
    let engine: MetricsEngine
    @ObservedObject var settings: SettingsStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 16) {
            SettingsSection(icon: "clock.arrow.circlepath", title: String(localized: "History"), color: DS.Accent.memory) {
                SettingsRow(label: String(localized: "Save history to disk")) {
                    Toggle("", isOn: $settings.persistHistoryEnabled).labelsHidden()
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "History")) {
                    Button(String(localized: "Open History Window")) {
                        NSApp.setActivationPolicy(.regular)
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "history")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if settings.persistHistoryEnabled {
                    SettingsDivider()
                    SettingsRow(label: String(localized: "Export")) {
                        Button(String(localized: "Export CSV…")) { engine.exportHistoryCSV() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Send a weekly summary on Monday morning")) {
                    Toggle("", isOn: $settings.weeklyDigestEnabled).labelsHidden()
                }
                SettingsDivider()
                SettingsRow(label: String(localized: "Write readings to a JSON file")) {
                    Toggle("", isOn: $settings.jsonSnapshotEnabled).labelsHidden()
                }
                if settings.jsonSnapshotEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "For status bar tools such as SwiftBar, xbar and SketchyBar. Updated every 5 seconds while the app runs, and deleted when you turn this off."))
                            .font(.caption)
                            .foregroundStyle(DS.Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Text(verbatim: SnapshotWriter.url.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(DS.Ink.tertiary)
                                .lineLimit(1)
                                .truncationMode(.head)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(SnapshotWriter.url.path, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "Copy path"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(16)
        .transaction { $0.animation = nil }
    }
}

// MARK: - Reusable section container

private struct SettingsSection<Content: View>: View {
    let icon: String
    let title: String
    let color: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashSectionHeader(icon: icon, title: title, color: color)
                .transaction { $0.animation = nil }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                shape.fill(DS.Surface.card)
                    .overlay(shape.strokeBorder(DS.hairline, lineWidth: 1))
            }
        }
        .transaction { $0.animation = nil }
    }
}

/// The hairline between rows inside a section.
private struct SettingsDivider: View {
    var body: some View {
        DS.hairline.frame(height: 1).padding(.vertical, 4)
    }
}

// MARK: - Row layout

private struct SettingsRow<Control: View>: View {
    let label: String
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack {
            Text(label).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            control()
        }
        .padding(.vertical, 3)
    }
}

private struct AlertMetricRow: View {
    let icon: String
    let label: String
    let color: Color
    @Binding var enabled: Bool
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: String

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 16)
                Text(label).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Toggle("", isOn: $enabled).labelsHidden()
            }
            if enabled {
                HStack(spacing: 8) {
                    Slider(value: $value, in: range, step: step)
                    Text(String(format: format, value))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(DS.Ink.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                .padding(.leading, 24)
            }
        }
        .padding(.vertical, 3)
    }
}
