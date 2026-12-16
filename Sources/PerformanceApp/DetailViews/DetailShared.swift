import SwiftUI
import AppKit
import Charts
import PerformanceAppCore

// Once a detail window has been opened, SwiftUI keeps its view tree alive after
// the window closes, and that tree stays subscribed to the engine's ~80
// @Published writes per second — so a window nobody can see keeps re-evaluating
// its body forever. Same pattern as the popover, fixed in 15afcd6 (see
// ExtraMenuBarController.mountPopoverContent / popoverDidClose).
//
// This was measured on 23 Jul and deliberately left alone: 6.5% after
// open/close vs 6.9% with nothing ever opened, i.e. lost in the noise. That
// call was right at the time and wrong a few hours later — `518f968` landed the
// same evening and took the idle floor from 5.3% to 2.5%. Re-measured 28 Jul
// against the lower floor, the same absolute cost is now the dominant one:
//
//     never opened a window       1.76% CPU / 78 MB
//     after one open + close      4.25% CPU / 108 MB   (and it never drops back)
//
// Confirmed with `sample <pid> 20` while CGWindowListCopyWindowInfo reported
// zero on-screen windows: the profile still contained MemoryDetailView.body
// .getter over Combine's Published.subscript.getter. The old comment ended with
// "revisit only if a future change makes this measurable" — this is that revisit.
//
// The fix is to unmount the content while the window is not visible. The old
// worry was that a reopened window would come back empty or mis-sized, since
// makeNSView runs once per window instance and SwiftUI reuses the window. That
// is handled by construction: the window's size comes from the outer .frame
// below (and from setContentSize in WindowFloatAccessor), never from the
// content, and the placeholder keeps the scroll content's height stable, so
// there is nothing left to collapse.
struct DetailWindow: View {
    let kind: MetricsEngine.Panel
    @ObservedObject var engine: MetricsEngine

    /// Mirrors the window's real on-screen visibility, driven by
    /// `WindowFloatAccessor` from the same occlusion/close events that already
    /// gate ps/nettop sampling. While false, the content tree is torn down and
    /// stops observing the engine entirely.
    @State private var isContentVisible = true

    var body: some View {
        ScrollView {
            Group {
                if isContentVisible {
                    DetailContent(kind: kind, engine: engine)
                } else {
                    // Holds the scroll content's height so nothing reflows while
                    // the real content is unmounted. Observes nothing.
                    Color.clear.frame(height: detailWindowHeight)
                }
            }
            .padding()
            .frame(width: detailWindowWidth, alignment: .leading)
        }
        .frame(width: detailWindowWidth, height: detailWindowHeight)
        .navigationTitle(kind.title)
        .background(DS.Surface.background)
        .themed(engine.settings)
        .background(WindowFloatAccessor(kind: kind, engine: engine,
                                        isContentVisible: $isContentVisible))
        .appColorScheme(engine.settings)
    }
}

/// The detail view for one metric, shared by the detail window and the
/// dashboard's overlay.
struct DetailContent: View {
    let kind: MetricsEngine.Panel
    @ObservedObject var engine: MetricsEngine

    var body: some View {
        switch kind {
        case .cpu:       CPUDetailView(engine: engine)
        case .memory:    MemoryDetailView(engine: engine)
        case .network:   NetworkDetailView(engine: engine)
        case .disk:      DiskDetailView(engine: engine)
        case .gpu:       GPUDetailView(engine: engine)
        case .battery:   BatteryDetailView(engine: engine)
        case .bluetooth: BluetoothDetailView(engine: engine)
        case .thermal:   ThermalDetailView(engine: engine)
        }
    }
}

let detailWindowWidth: CGFloat = 420
let detailWindowHeight: CGFloat = 540

func formatSpeed(_ kbps: Double) -> String {
    kbps > 1024 ? String(format: "%.2f MB/s", kbps / 1024) : String(format: "%.1f KB/s", kbps)
}

func batterySystemImage(_ pct: Int, charging: Bool = false) -> String {
    let suffix = charging ? ".bolt" : ""
    switch pct {
    case 76...: return "battery.100percent\(suffix)"
    case 51...: return "battery.75percent\(suffix)"
    case 26...: return "battery.50percent\(suffix)"
    case 11...: return "battery.25percent\(suffix)"
    default:    return "battery.0percent\(suffix)"
    }
}

func detailRow(_ label: String, _ value: String) -> some View {
    HStack {
        Text(label).font(.caption).foregroundStyle(DS.Ink.secondary)
        Spacer()
        Text(value).font(.caption.monospacedDigit())
    }
}

struct EarbudBatteryPill: View {
    let label: String
    let pct: Int
    @Environment(\.dashScale) private var s
    init(_ label: String, _ pct: Int) { self.label = label; self.pct = pct }
    var body: some View {
        HStack(spacing: 2 * s) {
            Text(label).font(.system(size: 10 * s)).foregroundStyle(DS.Ink.tertiary)
            Text(String(format: "%ld%%", pct)).font(.system(size: 10 * s).monospacedDigit()).foregroundStyle(pct < 20 ? DS.Severity.critical : DS.Ink.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(pct < 20 ? String(format: String(localized: "%ld percent, low battery"), pct) : String(format: String(localized: "%ld percent"), pct))
    }
}

// MARK: - Shared components

struct ChartStylePicker: View {
    @Binding var style: ChartDisplayStyle
    var body: some View {
        Picker("", selection: $style) {
            ForEach(ChartDisplayStyle.allCases) { s in
                Image(systemName: s.systemImage).tag(s)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 110)
    }
}

struct SectionCard<Content: View>: View {
    let accent: Color
    let content: Content
    /// `accent` tints the card's edge and corner wash; sections without one stay neutral.
    init(accent: Color = DS.Ink.tertiary, @ViewBuilder content: () -> Content) {
        self.accent = accent
        self.content = content()
    }
    var body: some View {
        DashCard(accent: accent, interactive: false) { content }
    }
}

/// The title row of a detail window: icon chip, title, and an optional control.
struct DetailHeader<Trailing: View>: View {
    let icon: String
    let title: String
    let color: Color
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            DashIconChip(systemName: icon, color: color, size: 30)
            Text(title)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .foregroundStyle(DS.Ink.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension DetailHeader where Trailing == EmptyView {
    init(icon: String, title: String, color: Color) {
        self.init(icon: icon, title: title, color: color) { EmptyView() }
    }
}

struct InfoButton: View {
    let text: String
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(DS.Ink.tertiary)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            Text(text)
                .font(.caption)
                .foregroundStyle(DS.Ink.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(width: 280)
        }
    }
}

// MARK: - Glossary

/// The "what is this?" affordance on a process row. Only appears for processes
/// the glossary knows about, which is deliberately a minority: an unfamiliar
/// system process is worth explaining, and an app the user installed themselves
/// is not.
private struct GlossaryButton: View {
    let processName: String
    let entry: GlossaryEntry
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: entry.expectedHigh ? "checkmark.circle" : "questionmark.circle")
                .font(.caption2)
                .foregroundStyle(entry.expectedHigh ? AnyShapeStyle(DS.Severity.good.opacity(0.85)) : AnyShapeStyle(.tertiary))
        }
        .buttonStyle(.plain)
        .help(entry.title)
        .accessibilityLabel(Text(String(format: String(localized: "What is %@?"), processName)))
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.title).font(.subheadline.weight(.semibold))
                if let vendor = entry.vendor {
                    Text(vendor).font(.caption2).foregroundStyle(DS.Ink.tertiary)
                }
                Text(entry.description)
                    .font(.caption)
                    .foregroundStyle(DS.Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.expectedHigh {
                    Label(String(localized: "High usage is normal for this one."),
                          systemImage: "checkmark.circle")
                        .font(.caption2)
                        .foregroundStyle(DS.Severity.good)
                        .padding(.top, 2)
                }
                Text(processName)
                    .font(.caption2.monospaced())
                    .foregroundStyle(DS.Ink.tertiary)
                    .padding(.top, 2)
            }
            .padding(14)
            .frame(width: 300, alignment: .leading)
        }
    }
}

// MARK: - Process list

/// A resource-usage list where an app and its helper processes appear as one
/// row that can be opened to show the individual processes.
///
/// Grouping is done in Core (`ProcessGrouping`); a row with no members renders
/// exactly as a plain process, so the disk and network lists, which have no
/// parent information to group on, are unaffected.
struct ProcessListView: View {
    let title: String
    let icon: String
    let color: Color
    let processes: [ProcessUsage]
    let unit: String
    let engine: MetricsEngine

    @State private var pendingKill: ProcessUsage?
    @State private var paused = false
    @State private var frozenList: [ProcessUsage] = []
    @State private var expanded: Set<String> = []

    private var displayed: [ProcessUsage] { paused ? frozenList : processes }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color)
                Spacer()
                Button {
                    if !paused { frozenList = Array(processes.prefix(engine.settings.topProcessCount)) }
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.circle.fill" : "pause.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(paused ? color : .secondary)
                }
                .buttonStyle(.plain)
                .help(paused ? String(localized: "Resume live updates") : String(localized: "Pause list"))
            }

            if displayed.isEmpty {
                Text(paused ? String(localized: "No data captured.") : String(localized: "Loading…"))
                    .font(.caption).foregroundStyle(DS.Ink.secondary)
            } else {
                ForEach(displayed.prefix(engine.settings.topProcessCount)) { proc in
                    VStack(alignment: .leading, spacing: 3) {
                        row(proc)
                        if expanded.contains(proc.id) {
                            ForEach(proc.members) { member in
                                memberRow(member)
                            }
                        }
                    }
                }
            }
        }
        .alert(
            String(format: String(localized: "Quit %@?"), pendingKill?.name ?? String(localized: "process")),
            isPresented: Binding(get: { pendingKill != nil }, set: { _ in pendingKill = nil }),
            presenting: pendingKill
        ) { proc in
            Button(String(localized: "Cancel"), role: .cancel) { }
            Button(String(localized: "Quit"), role: .destructive) {
                // A group row stands for several processes, so quitting it has
                // to reach all of them; quitting only the one whose pid the row
                // carries would leave the helpers running and the row would
                // barely move.
                if proc.members.isEmpty {
                    engine.terminateProcess(pid: proc.pid)
                } else {
                    for member in proc.members where member.pid > 0 {
                        engine.terminateProcess(pid: member.pid)
                    }
                }
                paused = false
            }
        } message: { proc in
            Text(proc.members.isEmpty
                 ? String(format: String(localized: "This sends a quit signal to the process (PID %ld). Unsaved work may be lost."), Int(proc.pid))
                 : String(format: String(localized: "This sends a quit signal to all %ld processes in this group. Unsaved work may be lost."), proc.members.count))
        }
    }

    /// A top-level row: one process, or an app with its helpers folded in.
    private func row(_ proc: ProcessUsage) -> some View {
        let known = GlossaryStore.shared.entry(for: proc.name)
        let isGroup = !proc.members.isEmpty
        // The glossary title, where there is one. "plugin-container" is Firefox
        // and "mds_stores" is Spotlight; showing the raw name asks the reader to
        // already know that, which is the opposite of what the glossary is for.
        // The raw name is still one click away, in the glossary popover.
        let display = known?.title ?? proc.name
        return HStack(spacing: 6) {
            // The space is reserved whether or not there is a chevron, so a
            // single process lines up with the groups around it instead of
            // starting a few points to their left.
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(DS.Ink.secondary)
                .rotationEffect(.degrees(expanded.contains(proc.id) ? 90 : 0))
                .frame(width: 9)
                .opacity(isGroup ? 1 : 0)
            Text(display)
                .font(.caption)
                .lineLimit(1)
                .help(display == proc.name ? "" : proc.name)
            if isGroup {
                // The count is the whole justification for the row reading
                // differently from the others, so it is stated rather than
                // implied by the chevron alone.
                Text(String(format: String(localized: "%ld processes"), proc.members.count))
                    .font(.caption2)
                    .foregroundStyle(DS.Ink.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(DS.Ink.secondary.opacity(0.12), in: Capsule())
            }
            if let known {
                GlossaryButton(processName: proc.name, entry: known)
            }
            Spacer()
            Text(String(format: "%.1f%@", proc.value, unit))
                .font(.caption.monospacedDigit())
                .foregroundStyle(DS.Ink.secondary)
            if proc.pid > 0 {
                Button { pendingKill = proc } label: {
                    Image(systemName: "xmark.circle")
                        .font(.caption2)
                        .foregroundStyle(DS.Ink.secondary)
                }
                .buttonStyle(.plain)
                .help(isGroup
                      ? String(format: String(localized: "Quit %@ and its helpers"), display)
                      : String(format: String(localized: "Quit %@"), display))
            }
        }
        .contentShape(Rectangle())
        // The whole row, not just the chevron. A 9-point target for something
        // this routine is a needless test of aim, and the buttons inside the row
        // take their own taps first, so nothing is shadowed by this.
        .onTapGesture {
            guard isGroup else { return }
            if expanded.contains(proc.id) { expanded.remove(proc.id) }
            else { expanded.insert(proc.id) }
        }
        .help(isGroup
              ? (expanded.contains(proc.id)
                 ? String(localized: "Hide the individual processes")
                 : String(localized: "Show the individual processes"))
              : "")
        .contextMenu {
            if proc.pid > 0 {
                Button(String(format: String(localized: "Quit %@"), display), role: .destructive) { pendingKill = proc }
            }
        }
    }

    /// One process inside an opened group. Indented, quieter, and showing its
    /// pid, since the names within a group are often near-identical and the pid
    /// is the only thing telling them apart.
    private func memberRow(_ member: ProcessUsage) -> some View {
        HStack(spacing: 6) {
            Text(GlossaryStore.shared.entry(for: member.name)?.title ?? member.name)
                .font(.caption2)
                .foregroundStyle(DS.Ink.secondary)
                .lineLimit(1)
            Text(verbatim: "\(member.pid)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(DS.Ink.tertiary)
            Spacer()
            Text(String(format: "%.1f%@", member.value, unit))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(DS.Ink.tertiary)
        }
        .padding(.leading, 15)
    }
}

// MARK: - Shared helpers

// MARK: - WiFi Signal Bars

struct WiFiSignalBars: View {
    let rssi: Int   // dBm, e.g. -55
    @Environment(\.dashScale) private var s

    private var bars: Int { WiFiSignal.bars(forRSSI: rssi) }

    private var label: String { WiFiSignal.label(forBars: bars) }

    private var color: Color {
        switch bars {
        case 4, 3: return DS.Severity.good
        case 2: return DS.Severity.elevated
        default: return DS.Severity.critical
        }
    }

    var body: some View {
        HStack(spacing: 10 * s) {
            // 4 bars of increasing height — decorative; the text alongside already
            // states the signal quality in words plus the raw dBm value.
            HStack(alignment: .bottom, spacing: 3 * s) {
                ForEach(1...4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2 * s)
                        .fill(i <= bars ? color : DS.Ink.secondary.opacity(0.25))
                        .frame(width: 7 * s, height: (CGFloat(i) * 5 + 4) * s)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 10 * s, weight: .semibold))
                    .foregroundStyle(color)
                Text("\(rssi) dBm")
                    .font(.system(size: 10 * s).monospacedDigit())
                    .foregroundStyle(DS.Ink.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Wi-Fi signal"))
        .accessibilityValue(String(format: String(localized: "%@, %ld dBm"), label, rssi))
    }
}

struct CopyableIPRow: View {
    let icon: String
    let label: String
    let value: String
    let iconColor: Color
    @State private var copied = false

    init(icon: String = "network", label: String, value: String, iconColor: Color = .secondary) {
        self.icon = icon
        self.label = label
        self.value = value
        self.iconColor = iconColor
    }

    var body: some View {
        HStack {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(iconColor)
                .frame(width: 14)
            Text(label).font(.caption).foregroundStyle(DS.Ink.secondary)
            Spacer()
            Text(value).font(.caption.monospacedDigit())
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption2)
                    .foregroundStyle(copied ? DS.Severity.good : DS.Ink.secondary)
            }
            .buttonStyle(.plain)
        }
    }
}

// Detail windows are standard titled windows, so opening one makes macOS show
// a Dock icon regardless of the accessory activation policy. Restore .accessory
// on close (if Show in Dock is off and this was the last visible window) the
// same way SettingsView's WindowFocuser does — otherwise opening a metric card
// permanently pins the Dock icon for the rest of the session.
//
// Also reports this window's actual on-screen visibility to the engine via
// `setPanelVisible`, so ps/nettop sampling for the CPU/Memory/Network panels
// only runs while their window is really visible (not minimized/fully
// occluded) — see `MetricsEngine.setPanelVisible`.
private struct WindowFloatAccessor: View {
    let kind: MetricsEngine.Panel
    let engine: MetricsEngine
    /// Drives `DetailWindow.isContentVisible` from the very same events that
    /// report visibility to the engine, so the content tree and the sampling
    /// gate can never disagree about whether this window is on screen.
    @Binding var isContentVisible: Bool

    var body: some View {
        WindowVisibilityAccessor(
            isVisible: $isContentVisible,
            configure: { window in
                window.level = .floating
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                // Force every detail window to exactly the same content size.
                // SwiftUI's frame/defaultSize hints are unreliable when windows
                // have been resized or when content height differs between tabs.
                window.setContentSize(NSSize(width: detailWindowWidth, height: detailWindowHeight))
                window.styleMask.remove(.resizable)
            },
            onVisibilityChange: { [weak engine] visible in
                engine?.setPanelVisible(visible, for: kind)
            },
            onClose: { [weak engine] window in
                restoreAccessoryPolicyIfLastWindow(besides: window, settings: engine?.settings)
            }
        )
    }
}
