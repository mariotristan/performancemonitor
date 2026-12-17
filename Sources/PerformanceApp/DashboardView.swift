import SwiftUI
import AppKit
import PerformanceAppCore

/// The all-metrics dashboard: one window with every metric at once, meant to sit
/// on a second monitor or take a whole display in full screen.
///
/// It is a normal window, not a panel, so macOS gives it the full-screen button
/// and its own Space. Everything is sized from the window: columns follow the
/// width, tile height fills the height when it can, and type and charts scale up
/// with the window so it stays readable from across a desk.
///
/// Like every window that observes the engine, its content is unmounted while
/// the window is not on screen, and it tells the engine which metrics it shows
/// so their samplers run only then. See `WindowVisibilityAccessor`.
struct DashboardView: View {
    @ObservedObject var engine: MetricsEngine

    @State private var isContentVisible = true
    /// What is open over the dashboard, if anything: a metric's full detail, or a
    /// dashboard-only tile shown enlarged (these have no detail view of their own).
    @State private var overlay = OverlayState<OverlayItem>()
    @FocusState private var overlayHasFocus: Bool
    @State private var window: NSWindow?
    /// In full screen every tile is fitted on screen at once; in a window it scrolls.
    @State private var isFullScreen = false
    @AppStorage("dashboard.keepOnTop") private var keepOnTop = false

    // Base sizes, at scale 1. Everything below is multiplied by the window's scale.
    private static let gap: CGFloat = 14
    private static let minimumTileHeight: CGFloat = 270

    /// What the popover shows, in the same order: the user's panel order, minus
    /// what they hid, and no battery tile on a Mac without a battery.
    private var panels: [MetricsEngine.Panel] {
        engine.settings.panelOrder.filter { panel in
            !engine.settings.hiddenPanels.contains(panel)
                && (panel != .battery || engine.batteryPercent != nil)
        }
    }

    /// The dashboard-only tiles after the panels, as ordered and not hidden in
    /// Settings → Panels.
    private var visibleTiles: [DashboardTile] { engine.settings.visibleDashboardTiles }

    @ViewBuilder
    private func dashboardOnlyTile(_ tile: DashboardTile, height: CGFloat, expanded: Bool = false) -> some View {
        switch tile {
        case .speedTest: SpeedTestTile(runner: engine.speedTest, engine: engine, height: height)
        case .services:  ServicesTile(monitor: engine.serviceStatus, height: height, expanded: expanded)
        case .aiUsage:   AIUsageTile(monitor: engine.aiUsage, height: height)
        case .ollama:    OllamaTile(monitor: engine.ollama, height: height)
        case .docker:    DockerTile(monitor: engine.docker, height: height)
        case .cloud:     CloudAccountsTile(monitor: engine.cloud, height: height)
        case .vpn:       VPNTile(monitor: engine.vpn, height: height)
        case .github:    GitHubTile(monitor: engine.github, height: height)
        case .homeServer, .homeServer2, .homeServer3, .homeServer4:
            if let slot = tile.homeServerSlot { HomeServerTile(monitor: engine.homeServers[slot - 1], height: height, expanded: expanded) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if isContentVisible { content } else { Color.clear }
        }
        .overlay {
            if isContentVisible, let item = overlay.current {
                Group {
                    switch item {
                    case .panel(let panel): detailOverlay(panel)
                    case .tile(let tile): tileOverlay(tile)
                    }
                }
                // The arrow keys move between tiles. A text field inside an
                // overlay keeps its own arrow keys, since it handles them first.
                .focusable()
                .focused($overlayHasFocus)
                .focusEffectDisabled()
                .onKeyPress(.leftArrow) { step(-1); return .handled }
                .onKeyPress(.rightArrow) { step(1); return .handled }
                .onAppear { overlayHasFocus = true }
            }
        }
        .onChange(of: isContentVisible) { _, visible in
            if !visible { apply(overlay.close()) }
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(DS.Surface.background)
        .themed(engine.settings)
        .background(WindowVisibilityAccessor(
            isVisible: $isContentVisible,
            configure: { win in
                window = win
                // The title bar is transparent so the dashboard runs edge to edge;
                // the traffic lights float over the header's top padding.
                win.titlebarAppearsTransparent = true
                win.titleVisibility = .hidden
                win.styleMask.insert(.fullSizeContentView)
                win.collectionBehavior.insert(.fullScreenPrimary)
                // Reopens on the display and at the size it was left, which on a
                // second monitor is the whole point.
                win.setFrameAutosaveName("PMDashboard")
                win.level = keepOnTop ? .floating : .normal
            },
            onVisibilityChange: { visible in
                engine.setDashboardPanels(visible ? Set(panels) : [])
            },
            onClose: { win in
                restoreAccessoryPolicyIfLastWindow(besides: win, settings: engine.settings)
            }
        ))
        .appColorScheme(engine.settings)
        .onChange(of: panels) { _, now in
            engine.setDashboardPanels(isContentVisible ? Set(now) : [])
        }
        .onChange(of: keepOnTop) { _, on in
            window?.level = on ? .floating : .normal
        }
        // "Keep on top" has no meaning in full screen, so the window goes back to
        // an ordinary level for the duration and is restored on the way out
        // according to the preference.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { note in
            guard let win = note.object as? NSWindow, win === window else { return }
            win.level = .normal
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            guard let win = note.object as? NSWindow, win === window else { return }
            isFullScreen = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            guard let win = note.object as? NSWindow, win === window else { return }
            isFullScreen = false
            win.level = keepOnTop ? .floating : .normal
        }
    }

    private var content: some View {
        GeometryReader { geo in
            // The speed test, services, AI usage and Ollama tiles come after the user's panels.
            let tileCount = panels.count + visibleTiles.count
            // Full screen: pick the columns and scale that put every tile on screen.
            let fit = isFullScreen
                ? DashboardLayout.fit(width: Double(geo.size.width), height: Double(geo.size.height), tileCount: tileCount)
                : nil
            let scale = fit.map { CGFloat($0.scale) }
                ?? CGFloat(DashboardLayout.scale(width: geo.size.width, height: geo.size.height))
            let columns = fit?.columns ?? DashboardLayout.columns(width: geo.size.width, tileCount: tileCount)
            let rows = fit?.rows ?? DashboardLayout.rows(tileCount: tileCount, columns: columns)
            let gap = Self.gap * scale
            // What the padding, header, verdict and the gaps between them take; all
            // of it grows with the scale, so what is left can be shared out between
            // the rows.
            let chrome = 146 * scale
            let tileHeight = CGFloat(DashboardLayout.tileHeight(
                available: Double(geo.size.height - chrome),
                rows: rows, gap: Double(gap), minimum: Double(Self.minimumTileHeight * scale)))

            ScrollView(fit == nil ? [.vertical] : []) {
                VStack(alignment: .leading, spacing: gap) {
                    header(scale: scale)
                    VerdictBanner(engine: engine, alerts: engine.alerts, openPanel: { open(.panel($0)) })
                        .environment(\.dashScale, scale)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns),
                              spacing: gap) {
                        ForEach(panels) { panel in
                            tile(for: panel, height: tileHeight)
                                .contentShape(Rectangle())
                                // One element per tile, so VoiceOver reads the tile
                                // top to bottom as a single button rather than as
                                // thirty loose labels.
                                .accessibilityElement(children: .combine)
                                .onTapGesture { open(.panel(panel)) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction(.default) { open(.panel(panel)) }
                        }
                        // A hidden tile is not in the view tree at all, so its
                        // monitor never starts polling.
                        ForEach(visibleTiles) { tile in
                            dashboardOnlyTile(tile, height: tileHeight)
                                .contentShape(Rectangle())
                                // Buttons and fields inside a tile take their own
                                // clicks first; only the rest of the tile expands it.
                                .onTapGesture { open(.tile(tile)) }
                        }
                    }
                }
                .padding(.horizontal, 20 * scale)
                .padding(.top, 34 * scale)
                .padding(.bottom, 20 * scale)
            }
            .environment(\.dashScale, scale)
        }
    }

    private func header(scale: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(String(localized: "Dashboard"))
                .font(.system(size: 26 * scale, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
            Spacer()
            // The green window button already does this, but it is easy to miss
            // under the transparent title bar, so the header says it in words.
            Button {
                guard let win = window else { return }
                // A window that reopens in a macOS tiled state (Fill, Left, ...)
                // gets a green-button menu without "Enter Full Screen". The API
                // itself still works as long as the window may go full screen
                // and sits at an ordinary level, so make sure of both first.
                if !win.styleMask.contains(.fullScreen) {
                    win.collectionBehavior.remove(.fullScreenNone)
                    win.collectionBehavior.insert(.fullScreenPrimary)
                    win.level = .normal
                }
                win.toggleFullScreen(nil)
            } label: {
                Label(isFullScreen ? String(localized: "Exit full screen") : String(localized: "Full screen"),
                      systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left"
                                                : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 12 * scale, weight: .medium))
                    .foregroundStyle(isFullScreen ? DS.Accent.cpu : DS.Ink.secondary)
                    .padding(.horizontal, 12 * scale)
                    .padding(.vertical, 6 * scale)
                    .background(Capsule().fill(DS.Surface.raised))
            }
            .buttonStyle(.plain)
            .disabled(window == nil)
            Button {
                keepOnTop.toggle()
            } label: {
                Label(String(localized: "Keep on top"), systemImage: keepOnTop ? "pin.fill" : "pin")
                    .font(.system(size: 12 * scale, weight: .medium))
                    .foregroundStyle(keepOnTop ? DS.Accent.cpu : DS.Ink.secondary)
                    .padding(.horizontal, 12 * scale)
                    .padding(.vertical, 6 * scale)
                    .background(Capsule().fill(DS.Surface.raised))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(keepOnTop ? .isSelected : [])
        }
    }

    @ViewBuilder
    private func tile(for panel: MetricsEngine.Panel, height: CGFloat) -> some View {
        switch panel {
        case .cpu:       CPUTile(engine: engine, height: height)
        case .memory:    MemoryTile(engine: engine, height: height)
        case .disk:      DiskTile(engine: engine, height: height)
        case .network:   NetworkTile(engine: engine, height: height)
        case .gpu:       GPUTile(engine: engine, height: height)
        case .thermal:   ThermalTile(engine: engine, height: height)
        case .battery:   BatteryTile(engine: engine, height: height)
        case .bluetooth: BluetoothTile(engine: engine, height: height)
        }
    }

    private func open(_ item: OverlayItem) {
        withAnimation(.easeOut(duration: 0.15)) { apply(overlay.open(item)) }
    }

    /// Every tile that can be opened, in the order the dashboard lists them.
    private var overlayItems: [OverlayItem] {
        panels.map(OverlayItem.panel) + visibleTiles.map(OverlayItem.tile)
    }

    private func step(_ direction: Int) {
        withAnimation(.easeOut(duration: 0.15)) {
            apply(direction < 0 ? overlay.openPrevious(in: overlayItems) : overlay.openNext(in: overlayItems))
        }
    }

    @ViewBuilder
    private func navigationButtons(size: CGFloat) -> some View {
        if overlayItems.count > 1 {
            HStack(spacing: 8) {
                Button { step(-1) } label: { Image(systemName: "chevron.left.circle.fill") }
                    .accessibilityLabel(String(localized: "Previous tile"))
                    .help(String(localized: "Previous tile (←)"))
                Button { step(1) } label: { Image(systemName: "chevron.right.circle.fill") }
                    .accessibilityLabel(String(localized: "Next tile"))
                    .help(String(localized: "Next tile (→)"))
            }
            .buttonStyle(.plain)
            .font(.system(size: size))
            .foregroundStyle(DS.Ink.tertiary)
        }
    }

    private func closeDetail() {
        withAnimation(.easeOut(duration: 0.15)) { apply(overlay.close()) }
    }

    /// A detail view's own samplers (per-process rates, ports, ...) run only
    /// while it is on screen, as they do for a detail window. Dashboard-only
    /// tiles have none to switch.
    private func apply(_ change: OverlayState<OverlayItem>.Change) {
        if case .panel(let panel)? = change.stop { engine.setPanelVisible(false, for: panel) }
        if case .panel(let panel)? = change.start { engine.setPanelVisible(true, for: panel) }
    }

    /// A dashboard-only tile at overlay size, so none of its rows are cut off.
    private func tileOverlay(_ tile: DashboardTile) -> some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { closeDetail() }
                    .accessibilityLabel(String(localized: "Close"))
                    .accessibilityAddTraits(.isButton)
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 10) {
                        navigationButtons(size: 18)
                        Button(action: closeDetail) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 22))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(DS.Ink.primary, DS.Surface.raised)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel(String(localized: "Close"))
                    }
                    dashboardOnlyTile(tile, height: max(300, min(geo.size.height - 120, 760)), expanded: true)
                        .frame(maxWidth: 640)
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
                }
                .padding(32)
            }
        }
        .transition(.opacity)
    }

    /// All of a metric's detail over a dimmed dashboard. Click outside, the
    /// close button or Esc dismisses it.
    private func detailOverlay(_ panel: MetricsEngine.Panel) -> some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { closeDetail() }
                .accessibilityLabel(String(localized: "Close"))
                .accessibilityAddTraits(.isButton)
            VStack(spacing: 0) {
                HStack {
                    Text(panel.title)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary)
                    Spacer()
                    navigationButtons(size: 14)
                    Button(action: closeDetail) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(DS.Ink.tertiary)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(String(localized: "Close"))
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                Divider().overlay(DS.hairline)
                ScrollView {
                    DetailContent(kind: panel, engine: engine)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: 560, maxHeight: 760)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.Surface.background))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DS.hairline, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
            .padding(32)
        }
        .transition(.opacity)
    }
}

/// What the overlay can show.
enum OverlayItem: Hashable {
    case panel(MetricsEngine.Panel)
    case tile(DashboardTile)
}

// MARK: - Scale

private struct DashScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// How much bigger than its base size the dashboard is drawn, from its window.
    var dashScale: CGFloat {
        get { self[DashScaleKey.self] }
        set { self[DashScaleKey.self] = newValue }
    }
}
