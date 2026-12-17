import SwiftUI
import PerformanceAppCore

// The dashboard's eight tiles. Each shows what the popover card shows, then uses
// the extra room for what the detail window would: a full chart with axes, the
// breakdown behind the number, and the biggest few processes.
//
// Sizes are written at their base and multiplied by `dashScale`, which the
// window sets from its own size.

// MARK: - Shared pieces

/// The frame every tile shares: icon chip, title, optional trailing label, and
/// the tile's own content below.
private struct DashTile<Trailing: View, Content: View>: View {
    let panel: MetricsEngine.Panel?
    let color: Color
    var title: String? = nil
    var icon: String? = nil
    let height: CGFloat
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    @Environment(\.dashScale) private var s

    var body: some View {
        DashCard(accent: color, height: height) {
            VStack(alignment: .leading, spacing: 10 * s) {
                HStack(spacing: 8 * s) {
                    DashIconChip(systemName: icon ?? panel?.icon ?? "questionmark", color: color, size: 28 * s)
                    Text(title ?? panel?.title ?? "")
                        .font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    trailing()
                }
                content()
            }
            // A backstop: whatever does not fit is cut off, not drawn over the
            // tile below.
            .clipped()
        }
        // A named group, so VoiceOver can say which tile it is in. (Tiles that
        // are a single button are combined by the dashboard instead.)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title ?? panel?.title ?? "")
    }
}

extension DashTile where Trailing == EmptyView {
    fileprivate init(panel: MetricsEngine.Panel?, color: Color, title: String? = nil, icon: String? = nil,
                     height: CGFloat, @ViewBuilder content: @escaping () -> Content) {
        self.init(panel: panel, color: color, title: title, icon: icon, height: height,
                  trailing: { EmptyView() }, content: content)
    }
}

/// A small caption: a label and its value.
private struct StatLine: View {
    let label: String
    let value: String
    var color: Color = DS.Ink.secondary
    @Environment(\.dashScale) private var s

    var body: some View {
        HStack(spacing: 6 * s) {
            Text(label).foregroundStyle(DS.Ink.secondary)
            Spacer(minLength: 4)
            Text(value).foregroundStyle(color == DS.Ink.secondary ? DS.Ink.primary : color)
                .monospacedDigit()
        }
        .font(.system(size: 12 * s, weight: .medium, design: .rounded))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The biggest few processes, as name and value.
private struct ProcessRows: View {
    let title: String
    let processes: [ProcessUsage]
    let unit: String
    let color: Color
    var limit = 3
    @Environment(\.dashScale) private var s

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            Text(title)
                .font(.system(size: 11 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.tertiary)
            ForEach(Array(processes.prefix(limit))) { proc in
                HStack(spacing: 8 * s) {
                    Text(proc.name).lineLimit(1).foregroundStyle(DS.Ink.primary)
                    Spacer(minLength: 4)
                    Text(String(format: unit == "%" ? "%.1f%%" : "%.1f\(unit)", proc.value))
                        .monospacedDigit().foregroundStyle(color)
                }
                .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .accessibilityElement(children: .combine)
            }
            if processes.isEmpty {
                Text(String(localized: "Measuring…"))
                    .font(.system(size: 12 * s)).foregroundStyle(DS.Ink.tertiary)
            }
        }
    }
}

/// One thin bar per core, performance cores bright and efficiency cores dimmer.
private struct CoreBars: View {
    let values: [Double]
    let performanceCount: Int
    let color: Color

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(values.indices, id: \.self) { i in
                    // A full-height column, so the whole strip answers a hover,
                    // not just the few pixels of a quiet core's bar.
                    ZStack(alignment: .bottom) {
                        Color.clear
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(i < performanceCount || performanceCount == 0 ? color : color.opacity(0.55))
                            .frame(height: max(3, geo.size.height * CGFloat(min(max(values[i], 0), 100) / 100)))
                    }
                    .frame(maxWidth: .infinity)
                    .help(String(format: String(localized: "Core %d: %.0f%%"), i + 1, values[i]))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Per-core"))
        .accessibilityValue(values.enumerated().map { String(format: String(localized: "Core %d: %.0f%%"), $0.offset + 1, $0.element) }
            .joined(separator: ", "))
    }
}

/// A single stacked bar made of coloured segments.
private struct SegmentBar: View {
    let segments: [(Double, Color)]
    let total: Double
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(segments.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(segments[i].1)
                        .frame(width: max(0, geo.size.width * CGFloat(segments[i].0 / max(total, 0.001))))
                }
                Spacer(minLength: 0)
            }
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(DS.Ink.tertiary.opacity(0.18)))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private func percent(_ v: Double) -> String { String(format: "%.0f", v) }

// MARK: - CPU

struct CPUTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    var body: some View {
        DashTile(panel: .cpu, color: MetricTheme.cpu, height: height) {
            HStack(alignment: .firstTextBaseline) {
                HeroValue(percent(engine.cpuUsagePercent), unit: "%", color: MetricTheme.cpu, size: 46 * s)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: String(localized: "User %.0f%%"), engine.cpuUserPercent))
                    Text(String(format: String(localized: "Sys %.0f%%"), engine.cpuSystemPercent))
                    Text(String(format: String(localized: "Idle %.0f%%"), engine.cpuIdlePercent))
                }
                .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary)
                .monospacedDigit()
            }
            MetricChart(values: engine.cpuHistory, unit: "%", fixedMax: 100, showAxes: true,
                        color: MetricTheme.cpu, style: .area,
                        accessibilityDescription: String(localized: "CPU usage history")) { String(format: "%.0f%%", $0) }
                .frame(minHeight: 60, maxHeight: .infinity)
            CoreBars(values: engine.perCoreUsage, performanceCount: engine.performanceCoreCount, color: MetricTheme.cpu)
                .frame(height: 30 * s)
            if height > 330 * s {
                ProcessRows(title: String(localized: "Top CPU"), processes: engine.topCPUProcesses,
                            unit: "%", color: MetricTheme.cpu)
            }
        }
    }
}

// MARK: - Memory

struct MemoryTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    var body: some View {
        DashTile(panel: .memory, color: MetricTheme.memory, height: height) {
            HStack(alignment: .firstTextBaseline) {
                HeroValue(String(format: "%.1f", engine.memoryUsedGB),
                          unit: String(format: String(localized: "/ %.0f GB"), engine.memoryTotalGB),
                          color: MetricTheme.memory, size: 46 * s)
                Spacer()
            }
            MetricChart(values: engine.memoryHistory, unit: "GB", fixedMax: max(engine.memoryTotalGB, 1),
                        showAxes: true, color: MetricTheme.memory, style: .area,
                        accessibilityDescription: String(localized: "Memory usage history")) { String(format: "%.0f GB", $0) }
                .frame(minHeight: 60, maxHeight: .infinity)
            SegmentBar(segments: [(engine.memoryAppGB, MetricTheme.memory),
                                  (engine.memoryWiredGB, MetricTheme.memory.opacity(0.65)),
                                  (engine.memoryCompressedGB, MetricTheme.memory.opacity(0.35))],
                       total: max(engine.memoryTotalGB, 1))
            HStack {
                Text(String(format: String(localized: "App %.1fGB"), engine.memoryAppGB))
                Spacer()
                Text(String(format: String(localized: "Wired %.1fGB"), engine.memoryWiredGB))
                Spacer()
                Text(String(format: String(localized: "Cmp %.1fGB"), engine.memoryCompressedGB))
            }
            .font(.system(size: 12 * s, weight: .medium, design: .rounded))
            .foregroundStyle(DS.Ink.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if height > 330 * s {
                ProcessRows(title: String(localized: "Top Memory"), processes: engine.topMemoryProcesses,
                            unit: "%", color: MetricTheme.memory)
            } else {
                Text(String(format: String(localized: "Swap used: %@ GB"), String(format: "%.2f", engine.swapUsedGB)))
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary)
            }
        }
    }
}

// MARK: - Disk

struct DiskTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    private var volumes: [VolumeInfo] {
        engine.volumes.filter { engine.settings.showRemovableVolumes || !$0.isRemovable }
    }

    var body: some View {
        DashTile(panel: .disk, color: MetricTheme.disk, height: height) {
            HStack(alignment: .firstTextBaseline, spacing: 18 * s) {
                speed(String(localized: "Read"), engine.diskReadKBps, MetricTheme.disk)
                speed(String(localized: "Write"), engine.diskWriteKBps, MetricTheme.diskWrite)
                Spacer()
            }
            VStack(spacing: 2) {
                MetricChart(values: engine.diskReadHistory, fixedMax: sharedMax, showAxes: false,
                            showGridLines: true, fillFrame: true, color: MetricTheme.disk, style: .area,
                            accessibilityDescription: String(localized: "Disk read speed history"),
                            valueFormatter: formatSpeed)
                MetricChart(values: engine.diskWriteHistory, fixedMax: sharedMax, showAxes: false,
                            showGridLines: true, fillFrame: true, color: MetricTheme.diskWrite, style: .area,
                            accessibilityDescription: String(localized: "Disk write speed history"),
                            valueFormatter: formatSpeed)
            }
            .frame(minHeight: 60, maxHeight: .infinity)
            ForEach(volumes.prefix(2)) { volume in
                VStack(alignment: .leading, spacing: 4 * s) {
                    HStack {
                        Text(volume.name).lineLimit(1).foregroundStyle(DS.Ink.primary)
                        Spacer()
                        Text(String(format: String(localized: "%.1f GB free"), volume.freeGB))
                            .foregroundStyle(DS.Ink.secondary).monospacedDigit()
                    }
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    DashBar(fraction: (volume.totalGB - volume.freeGB) / max(volume.totalGB, 1),
                            color: MetricTheme.disk, height: 7 * s)
                }
            }
        }
    }

    private var sharedMax: Double { absoluteMax(engine.diskReadHistory, engine.diskWriteHistory) }

    private func speed(_ label: String, _ kbps: Double, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
            Text(label).font(.system(size: 12 * s, weight: .bold, design: .rounded)).foregroundStyle(color)
                .lineLimit(1)
            Text(formatSpeed(kbps))
                .font(.system(size: 26 * s, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(DS.Ink.primary)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Network

struct NetworkTile: View {
    @ObservedObject var engine: MetricsEngine
    @ObservedObject private var location: LocationPermission
    let height: CGFloat

    init(engine: MetricsEngine, height: CGFloat) {
        self.engine = engine
        self.height = height
        _location = ObservedObject(wrappedValue: engine.locationPermission)
    }

    /// The Wi-Fi name, or the one-click way to let macOS reveal it. macOS hides the
    /// name from apps until Location Services is allowed for them; this app never
    /// reads a location, and only asks when the user clicks.
    @ViewBuilder
    private var wifiNameRow: some View {
        switch WiFiName.state(onWiFi: engine.isConnected && engine.connectionType == "Wi-Fi",
                              ssid: engine.wifiSSID, authorization: location.authorization) {
        case .name(let name):
            StatLine(label: String(localized: "Network"), value: name)
        case .canRequest:
            wifiNameButton(String(localized: "Show Wi-Fi name"), icon: "wifi") { location.request() }
        case .blocked:
            wifiNameButton(String(localized: "Allow Location Services to show the Wi-Fi name"), icon: "location.slash") {
                location.openSystemSettings()
            }
        case .notOnWiFi, .unknown:
            EmptyView()
        }
    }

    private func wifiNameButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 10 * s).padding(.vertical, 5 * s)
                .background(Capsule().fill(DS.Surface.raised))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Off" when the lookup is switched off in Settings, rather than "Looking up…" forever.
    private var publicIPText: String {
        switch PublicIPDisplay.state(lookupEnabled: engine.settings.publicIPEnabled, address: engine.publicIP) {
        case .off:             return String(localized: "Off")
        case .lookingUp:       return String(localized: "Looking up…")
        case .address(let ip): return ip
        }
    }
    @Environment(\.dashScale) private var s

    private var primaryAddress: String {
        engine.localInterfaces.first(where: { $0.isPrimary })?.address
            ?? engine.localInterfaces.first?.address ?? "—"
    }

    var body: some View {
        DashTile(panel: .network, color: MetricTheme.networkDown, height: height, trailing: {
            HStack(spacing: 5) {
                Circle().fill(engine.isConnected ? DS.Severity.good : DS.Severity.critical)
                    .frame(width: 8 * s, height: 8 * s).accessibilityHidden(true)
                Text(engine.isConnected ? engine.connectionType : String(localized: "No connection"))
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).lineLimit(1)
            }
        }) {
            HStack(alignment: .firstTextBaseline, spacing: 12 * s) {
                rate("arrow.down", engine.downloadSpeedKBps, MetricTheme.networkDown)
                rate("arrow.up", engine.uploadSpeedKBps, MetricTheme.networkUp)
                Spacer()
            }
            VStack(spacing: 2) {
                MetricChart(values: engine.downloadHistory, fixedMax: sharedMax, showAxes: false,
                            showGridLines: true, fillFrame: true, color: MetricTheme.networkDown, style: .area,
                            accessibilityDescription: String(localized: "Download speed history"),
                            valueFormatter: formatSpeed)
                MetricChart(values: engine.uploadHistory, fixedMax: sharedMax, showAxes: false,
                            showGridLines: true, fillFrame: true, color: MetricTheme.networkUp, style: .area,
                            accessibilityDescription: String(localized: "Upload speed history"),
                            valueFormatter: formatSpeed)
            }
            .frame(minHeight: 60, maxHeight: .infinity)
            HStack(alignment: .top, spacing: 16 * s) {
                VStack(spacing: 4 * s) {
                    wifiNameRow
                    StatLine(label: String(localized: "Local IP"), value: primaryAddress)
                    StatLine(label: String(localized: "Public IP"), value: publicIPText)
                    if let ms = engine.pingLatencyMs {
                        StatLine(label: String(localized: "Connectivity Check"),
                                 value: String(format: "%.0f ms", ms),
                                 color: ms < 100 ? DS.Severity.good : ms < 300 ? DS.Severity.elevated : DS.Severity.critical)
                    }
                }
                if let rssi = engine.wifiRSSI {
                    WiFiSignalBars(rssi: rssi)
                }
            }
        }
        .onAppear { location.refresh() }
    }

    private var sharedMax: Double { absoluteMax(engine.downloadHistory, engine.uploadHistory) }

    private func rate(_ icon: String, _ kbps: Double, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
            Image(systemName: icon).font(.system(size: 16 * s, weight: .bold)).foregroundStyle(color)
            Text(formatSpeed(kbps))
                .font(.system(size: 24 * s, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(DS.Ink.primary)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

// MARK: - GPU

struct GPUTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    var body: some View {
        DashTile(panel: .gpu, color: MetricTheme.gpu, height: height) {
            HStack(alignment: .firstTextBaseline) {
                HeroValue(percent(engine.gpuUsagePercent), unit: "%", color: MetricTheme.gpu, size: 46 * s)
                Spacer()
                Text(engine.gpuName)
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).lineLimit(1)
            }
            MetricChart(values: engine.gpuHistory, unit: "%", fixedMax: 100, showAxes: true,
                        color: MetricTheme.gpu, style: .area,
                        accessibilityDescription: String(localized: "GPU usage history")) { String(format: "%.0f%%", $0) }
                .frame(minHeight: 60, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 3 * s) {
                ForEach(engine.displays.prefix(3)) { d in
                    HStack(spacing: 6 * s) {
                        Image(systemName: d.isMain ? "display" : "display.2")
                            .font(.system(size: 11 * s)).foregroundStyle(MetricTheme.gpu)
                        Text(d.name).lineLimit(1).foregroundStyle(DS.Ink.secondary)
                        Spacer(minLength: 4)
                        Text("\(d.width)×\(d.height)").foregroundStyle(DS.Ink.tertiary).monospacedDigit()
                    }
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                }
            }
        }
    }
}

// MARK: - Thermal

struct ThermalTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    /// Name, reading, and the sensor category whose scale judges it: a battery
    /// is warm at a temperature that is ordinary for a CPU.
    private var readings: [(name: String, celsius: Double, category: String)] {
        var out: [(name: String, celsius: Double, category: String)] = []
        if let t = engine.cpuTemperatureC { out.append((String(localized: "CPU"), t, "CPU")) }
        if let t = engine.gpuTemperatureC { out.append((String(localized: "GPU"), t, "GPU")) }
        if let t = engine.batteryTemperatureC { out.append((String(localized: "Battery"), t, "Battery")) }
        return out
    }

    private var hottest: (celsius: Double, category: String)? {
        readings.max { $0.celsius < $1.celsius }.map { ($0.celsius, $0.category) }
    }

    var body: some View {
        DashTile(panel: .thermal, color: engine.thermalState.color, height: height, trailing: {
            HStack(spacing: 5) {
                Circle().fill(engine.thermalState.color).frame(width: 8 * s, height: 8 * s).accessibilityHidden(true)
                Text(engine.thermalState.label)
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).lineLimit(1)
            }
        }) {
            if let top = hottest {
                HeroValue(percent(top.celsius), unit: "°C",
                          color: MetricTheme.sensorTempColor(top.celsius, category: top.category), size: 46 * s)
            }
            VStack(spacing: 6 * s) {
                ForEach(readings, id: \.name) { reading in
                    StatLine(label: reading.name, value: String(format: "%.0f°C", reading.celsius),
                             color: MetricTheme.sensorTempColor(reading.celsius, category: reading.category))
                }
                if height >= 305 * s {
                    ForEach(engine.extendedTemperatures.sorted { $0.celsius > $1.celsius }.prefix(3)) { r in
                        StatLine(label: r.label, value: String(format: "%.0f°C", r.celsius),
                                 color: MetricTheme.sensorTempColor(r.celsius, category: r.category))
                    }
                }
            }
            if !engine.powerHistory.isEmpty {
                GlowSparkline(values: engine.powerHistory, color: MetricTheme.temperature)
                    .frame(minHeight: 40, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            if let watts = engine.systemPowerWatts {
                StatLine(label: String(localized: "Power"), value: String(format: "%.1f W", watts))
            }
            if height >= 345 * s {
                ForEach(engine.fans) { fan in
                    StatLine(label: fan.label, value: String(format: String(localized: "%d rpm"), fan.actual))
                }
            }
        }
    }
}

// MARK: - Battery

struct BatteryTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    private var color: Color {
        guard let p = engine.batteryPercent else { return MetricTheme.battery }
        if engine.batteryIsCharging { return MetricTheme.battery }
        if p < 20 { return DS.Severity.critical }
        if p < 50 { return DS.Severity.elevated }
        return MetricTheme.battery
    }

    private var timeText: String? {
        guard let m = engine.batteryTimeRemainingMinutes, m > 0 else { return nil }
        return String(format: String(localized: "%ldh %ldm"), m / 60, m % 60)
    }

    var body: some View {
        DashTile(panel: .battery, color: color, icon: engine.batteryIsCharging ? "battery.100percent.bolt" : "battery.75percent",
                 height: height, trailing: {
            Text(engine.batteryIsCharging ? String(localized: "Charging") : String(localized: "On Battery"))
                .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(engine.batteryIsCharging ? MetricTheme.battery : DS.Ink.secondary)
        }) {
            if let p = engine.batteryPercent {
                HeroValue(String(format: "%ld", p), unit: "%", color: color, size: 46 * s)
                DashBar(fraction: Double(p) / 100, color: color, height: 9 * s)
            }
            VStack(spacing: 6 * s) {
                StatLine(label: String(localized: "Source"), value: engine.powerSourceName)
                if let t = timeText {
                    StatLine(label: engine.batteryIsCharging ? String(localized: "Time to full") : String(localized: "Time remaining"), value: t)
                }
                if let h = engine.batteryHealthPercent {
                    StatLine(label: String(localized: "Health"), value: String(format: "%.0f%%", h))
                }
                if let c = engine.batteryCycleCount {
                    StatLine(label: String(localized: "Cycle count"), value: "\(c)")
                }
                StatLine(label: String(localized: "Condition"), value: engine.batteryCondition)
                if let v = engine.batteryVoltage, let a = engine.batteryAmperage {
                    StatLine(label: String(localized: "Power"), value: String(format: "%.1f W", v * abs(Double(a)) / 1000))
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Bluetooth

struct BluetoothTile: View {
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    private var connected: [BluetoothDevice] { engine.bluetoothDevices.filter { $0.isConnected } }

    var body: some View {
        DashTile(panel: .bluetooth, color: DS.Accent.bluetooth, height: height) {
            Text(String(format: String(localized: "%ld connected"), connected.count))
                .font(.system(size: 30 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
                .lineLimit(1).minimumScaleFactor(0.6)
            if connected.isEmpty {
                Text(String(localized: "No devices connected"))
                    .font(.system(size: 13 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary)
            }
            VStack(spacing: 8 * s) {
                ForEach(connected.prefix(6)) { device in
                    HStack(spacing: 8 * s) {
                        Image(systemName: device.icon).font(.system(size: 13 * s))
                            .foregroundStyle(DS.Accent.bluetooth).frame(width: 18 * s)
                        Text(device.name).lineLimit(1).foregroundStyle(DS.Ink.primary)
                        Spacer(minLength: 4)
                        if device.batteryLeft != nil || device.batteryRight != nil || device.batteryCase != nil {
                            HStack(spacing: 4) {
                                if let l = device.batteryLeft { EarbudBatteryPill("L", l) }
                                if let r = device.batteryRight { EarbudBatteryPill("R", r) }
                                if let c = device.batteryCase { EarbudBatteryPill(String(localized: "Case"), c) }
                            }
                        } else if let pct = device.batteryPercent {
                            Text(String(format: "%ld%%", pct)).monospacedDigit()
                                .foregroundStyle(pct < 20 ? DS.Severity.critical : DS.Ink.secondary)
                        }
                    }
                    .font(.system(size: 13 * s, weight: .medium, design: .rounded))
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Speed test

/// The one tile that does nothing until asked: a Run button, then download,
/// upload and responsiveness from macOS's own `networkQuality`.
struct SpeedTestTile: View {
    @ObservedObject var runner: SpeedTestRunner
    /// Read only for the live rate while a test runs.
    @ObservedObject var engine: MetricsEngine
    let height: CGFloat
    @Environment(\.dashScale) private var s

    private let color = MetricTheme.networkDown

    var body: some View {
        DashTile(panel: nil, color: color, title: String(localized: "Speed Test"),
                 icon: "speedometer", height: height, trailing: {
            if !runner.history.entries.isEmpty, !runner.isRunning {
                Button { runner.clearHistory() } label: {
                    Image(systemName: "trash").font(.system(size: 12 * s, weight: .semibold))
                        .foregroundStyle(DS.Ink.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Clear history"))
                .accessibilityLabel(String(localized: "Clear history"))
            }
        }) {
            switch runner.state {
            case .idle:
                if let last = runner.history.entries.first {
                    // After a relaunch: the last run, from the stored history.
                    finished(last.result, last.date)
                } else {
                    prompt(String(localized: "Measures download, upload and responsiveness. It uses your connection for about 20 seconds."),
                           button: String(localized: "Run test"))
                }
            case .running(let since):
                running(since: since)
            case .finished(let result, let date):
                finished(result, date)
            case .failed(let message):
                prompt(message, button: String(localized: "Try again"))
            }
        }
    }

    private func prompt(_ text: String, button: String) -> some View {
        VStack(alignment: .leading, spacing: 12 * s) {
            Text(text)
                .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            runButton(button)
        }
    }

    @State private var peakMbps: Double = 0

    private func running(since start: Date) -> some View {
        let down = SpeedGaugeScale.megabits(fromKBps: engine.downloadSpeedKBps)
        let up = SpeedGaugeScale.megabits(fromKBps: engine.uploadSpeedKBps)
        let ceiling = SpeedGaugeScale.ceiling(forMbps: max(peakMbps, down))
        return VStack(spacing: 8 * s) {
            SpeedGauge(mbps: down, ceiling: ceiling, color: color)
                .frame(maxHeight: .infinity)
            HStack(spacing: 16 * s) {
                live("arrow.down", down, MetricTheme.networkDown)
                live("arrow.up", up, MetricTheme.networkUp)
            }
            TimelineView(.periodic(from: start, by: 0.25)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(start))
                VStack(spacing: 5 * s) {
                    ProgressView(value: min(elapsed / SpeedTestRunner.duration, 1))
                        .tint(color)
                    HStack {
                        Text(String(localized: "Testing…"))
                        Spacer()
                        Text(String(format: String(localized: "%d s"), Int(elapsed)))
                            .monospacedDigit()
                    }
                    .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary)
                }
            }
            Button { runner.cancel() } label: { pill(String(localized: "Cancel"), filled: false) }
                .buttonStyle(.plain)
        }
        .onChange(of: down) { _, now in peakMbps = max(peakMbps, now) }
        .onAppear { peakMbps = 0 }
    }

    private func live(_ icon: String, _ mbps: Double, _ tint: Color) -> some View {
        HStack(spacing: 5 * s) {
            Image(systemName: icon).font(.system(size: 12 * s, weight: .bold)).foregroundStyle(tint)
            Text(SpeedTestResult.formatMbps(mbps * 1_000_000))
                .font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        // "Download, 63 Mbps" rather than the arrow symbol's own name.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(icon == "arrow.down" ? String(localized: "Download") : String(localized: "Upload"))
        .accessibilityValue(SpeedTestResult.formatMbps(mbps * 1_000_000))
    }

    private func finished(_ r: SpeedTestResult, _ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 10 * s) {
            HStack(alignment: .firstTextBaseline, spacing: 14 * s) {
                figure("arrow.down", r.downloadBitsPerSecond, MetricTheme.networkDown)
                figure("arrow.up", r.uploadBitsPerSecond, MetricTheme.networkUp)
                Spacer()
            }
            VStack(spacing: 4 * s) {
                StatLine(label: String(localized: "Responsiveness"), value: ratingText(r.rating),
                         color: ratingColor(r.rating))
                StatLine(label: String(localized: "Idle latency"), value: String(format: "%.0f ms", r.baseLatencyMs))
                if let name = r.interface { StatLine(label: String(localized: "Interface"), value: name) }
                StatLine(label: String(localized: "Tested"), value: testedText(date))
            }
            history
            Spacer(minLength: 0)
            runButton(String(localized: "Run again"))
        }
    }

    /// Today's runs show the time; older ones, from a previous day, add the date.
    private func testedText(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Download over the stored runs, and when the tile is tall enough the last
    /// three. A short tile gets only the chart.
    @ViewBuilder private var history: some View {
        let series = runner.history.downloadSeriesMbps()
        if series.count >= 2 {
            VStack(alignment: .leading, spacing: 4 * s) {
                Text(String(format: String(localized: "Download, last %d runs"), series.count))
                    .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary)
                GlowSparkline(values: series, color: MetricTheme.networkDown,
                              accessibilityDescription: String(localized: "Download speed over recent runs"),
                              valueFormatter: { SpeedTestResult.formatMbps($0 * 1_000_000) })
                    .frame(height: 38 * s)
            }
            if height >= 330 * s {
                VStack(alignment: .leading, spacing: 3 * s) {
                    Text(String(localized: "Last runs"))
                        .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                    ForEach(Array(runner.history.recent(3).enumerated()), id: \.offset) { _, entry in
                        HStack {
                            Text(Calendar.current.isDateInToday(entry.date)
                                 ? entry.date.formatted(date: .omitted, time: .shortened)
                                 : entry.date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                                .foregroundStyle(DS.Ink.secondary).lineLimit(1)
                            Spacer()
                            Text("↓ \(SpeedTestResult.formatMbps(entry.result.downloadBitsPerSecond))")
                            Text("↑ \(SpeedTestResult.formatMbps(entry.result.uploadBitsPerSecond))")
                        }
                        .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.primary).monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(testedText(entry.date))
                        .accessibilityValue(String(format: "%@ %@, %@ %@",
                                                   String(localized: "Download"), SpeedTestResult.formatMbps(entry.result.downloadBitsPerSecond),
                                                   String(localized: "Upload"), SpeedTestResult.formatMbps(entry.result.uploadBitsPerSecond)))
                    }
                }
            }
        }
    }

    private func figure(_ icon: String, _ bps: Double, _ tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
            Image(systemName: icon).font(.system(size: 16 * s, weight: .bold)).foregroundStyle(tint)
            Text(SpeedTestResult.formatMbps(bps))
                .font(.system(size: 24 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(icon == "arrow.down" ? String(localized: "Download") : String(localized: "Upload"))
        .accessibilityValue(SpeedTestResult.formatMbps(bps))
    }

    private func runButton(_ title: String) -> some View {
        Button { runner.run() } label: { pill(title, filled: true) }
            .buttonStyle(.plain)
    }

    private func pill(_ title: String, filled: Bool) -> some View {
        Text(title)
            .font(.system(size: 13 * s, weight: .semibold, design: .rounded))
            .foregroundStyle(filled ? Color.white : DS.Ink.secondary)
            .padding(.horizontal, 16 * s).padding(.vertical, 7 * s)
            .background(Capsule().fill(filled ? DS.Accent.cpu : DS.Surface.raised))
    }

    private func ratingText(_ r: SpeedTestResult.Rating) -> String {
        switch r {
        case .low:    return String(localized: "Low")
        case .medium: return String(localized: "Medium")
        case .high:   return String(localized: "High")
        }
    }

    private func ratingColor(_ r: SpeedTestResult.Rating) -> Color {
        switch r {
        case .low:    return DS.Severity.elevated
        case .medium: return DS.Ink.secondary
        case .high:   return DS.Severity.good
        }
    }
}

/// A 270° dial: the live download rate as a glowing arc, with the figure in the
/// middle and the dial's top speed at its right foot.
private struct SpeedGauge: View {
    let mbps: Double
    let ceiling: Double
    let color: Color

    @Environment(\.dashScale) private var s
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let sweep = 0.75   // fraction of the circle the dial covers

    var body: some View {
        let fraction = SpeedGaugeScale.fraction(mbps: mbps, ceiling: ceiling)
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let line = max(side * 0.09, 6)
            ZStack {
                Circle().trim(from: 0, to: sweep)
                    .stroke(color.opacity(0.14), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: max(sweep * fraction, 0.004))
                    .stroke(AngularGradient(colors: [color.opacity(0.5), color], center: .center,
                                            startAngle: .degrees(0), endAngle: .degrees(360 * sweep)),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .shadow(color: color.opacity(0.5), radius: 4)
                VStack(spacing: 0) {
                    Text(String(format: mbps < 10 ? "%.1f" : "%.0f", mbps))
                        .font(.system(size: side * 0.26, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary).monospacedDigit()
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text("Mbps")
                        .font(.system(size: max(side * 0.085, 10), weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                }
                Text(ceiling >= 1000 ? String(format: "%.1f G", ceiling / 1000) : String(format: "%.0f", ceiling))
                    .font(.system(size: max(side * 0.075, 9), weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.tertiary)
                    .position(x: geo.size.width / 2 + side * 0.33, y: geo.size.height / 2 + side * 0.46)
            }
            .padding(line / 2)
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: mbps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Live download speed"))
        .accessibilityValue(String(format: "%.0f Mbps", mbps))
    }
}

// MARK: - Services

/// GitHub, Azure, AWS and Google Cloud, as each reports itself on its own
/// public status page. Polls only while this tile is on screen.
struct ServicesTile: View {
    @ObservedObject var monitor: ServiceStatusMonitor
    let height: CGFloat
    /// True in the overlay: every provider lists each open incident in full.
    var expanded = false
    @Environment(\.dashScale) private var s
    @Environment(\.openURL) private var openURL

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.bluetooth, title: String(localized: "Services"),
                 icon: "cloud", height: height, trailing: {
            Button { Task { await monitor.refresh() } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12 * s, weight: .semibold))
                    .foregroundStyle(DS.Ink.secondary)
                    .opacity(monitor.isRefreshing ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(monitor.isRefreshing)
            .accessibilityLabel(String(localized: "Check now"))
        }) {
            VStack(spacing: 6 * s) {
                // The rows scroll when they do not all fit, so the footer below is
                // never pushed onto the tile's border.
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6 * s) {
                        ForEach(ServiceStatusMonitor.providers) { provider in
                            row(provider)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                Text(footer)
                    .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { await monitor.poll() }
    }

    private var footer: String {
        guard let t = monitor.lastChecked else { return String(localized: "Checking…") }
        return String(format: String(localized: "Each provider's own status page · checked %@"),
                      t.formatted(date: .omitted, time: .shortened))
    }

    private func row(_ provider: ServiceStatusMonitor.Provider) -> some View {
        let reading = monitor.reading(for: provider)
        return Button { openURL(provider.page) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10 * s) {
                Circle().fill(color(reading)).frame(width: 9 * s, height: 9 * s)
                    .shadow(color: color(reading).opacity(0.6), radius: 3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1 * s) {
                    Text(provider.name)
                        .font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary)
                    Text(detail(reading))
                        .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                        .lineLimit(expanded ? nil : 2)
                    if expanded, case .status(let st) = reading { incidentList(st) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10 * s).padding(.vertical, 7 * s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10 * s, style: .continuous).fill(DS.Surface.raised.opacity(0.6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(String(localized: "Opens the status page"))
    }

    @ViewBuilder
    private func incidentList(_ st: ProviderStatus) -> some View {
        if st.incidentDetails.isEmpty && st.health != .operational {
            ForEach(Array(st.incidents.enumerated()), id: \.offset) { _, name in
                Text("• " + name).font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.primary).fixedSize(horizontal: false, vertical: true)
            }
        }
        ForEach(Array(st.incidentDetails.enumerated()), id: \.offset) { _, incident in
            VStack(alignment: .leading, spacing: 1 * s) {
                HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
                    Text("• " + incident.title)
                        .font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary)
                    if let started = incident.started {
                        Text(String(format: String(localized: "since %@"),
                                    started.formatted(.relative(presentation: .named))))
                            .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                            .foregroundStyle(DS.Ink.tertiary)
                    }
                    if let link = incident.link {
                        Button { openURL(link) } label: {
                            Image(systemName: "arrow.up.right.square").font(.system(size: 11 * s))
                        }
                        .buttonStyle(.plain).foregroundStyle(DS.Ink.secondary)
                        .accessibilityLabel(String(localized: "Open the incident page"))
                    }
                }
                if let detail = incident.detail {
                    Text(detail).font(.system(size: 11 * s, weight: .regular, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(.leading, 8 * s).padding(.top, 2 * s)
        }
    }

    private func color(_ r: ServiceStatusMonitor.Reading) -> Color {
        switch r {
        case .loading, .unavailable: return DS.Ink.tertiary
        case .status(let st):
            switch st.health {
            case .operational: return DS.Severity.good
            case .degraded:    return DS.Severity.elevated
            case .outage:      return DS.Severity.critical
            }
        }
    }

    private func detail(_ r: ServiceStatusMonitor.Reading) -> String {
        switch r {
        case .loading:     return String(localized: "Checking…")
        case .unavailable: return String(localized: "Couldn't check")
        case .status(let st):
            return st.health == .operational ? String(localized: "All systems operational") : st.summary
        }
    }
}

// MARK: - AI usage

/// Copilot's credit allowance and Claude Code's usage. Copilot comes from
/// GitHub with a token the user pastes; Claude's tokens come from its own logs
/// on this Mac, and its spend is a figure the user keeps up to date by hand.
struct AIUsageTile: View {
    @ObservedObject var monitor: AIUsageMonitor
    let height: CGFloat
    @Environment(\.dashScale) private var s
    @State private var showingSettings = false

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.memory, title: String(localized: "AI Usage"),
                 icon: "sparkles", height: height, trailing: {
            HStack(spacing: 10 * s) {
                Button { Task { await monitor.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").opacity(monitor.isRefreshing ? 0.4 : 1)
                }
                .disabled(monitor.isRefreshing)
                .accessibilityLabel(String(localized: "Check now"))
                Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel(String(localized: "AI usage settings"))
                    .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                        AIUsageSettings(monitor: monitor)
                    }
            }
            .font(.system(size: 12 * s, weight: .semibold))
            .foregroundStyle(DS.Ink.secondary)
            .buttonStyle(.plain)
        }) {
            VStack(alignment: .leading, spacing: 14 * s) {
                copilotSection
                Divider().overlay(DS.hairline)
                claudeSection
                Spacer(minLength: 0)
            }
        }
        .task { await monitor.poll() }
    }

    // MARK: Copilot

    private var copilotSection: some View {
        VStack(alignment: .leading, spacing: 6 * s) {
            sectionTitle("GitHub Copilot")
            switch monitor.copilot {
            case .noToken:
                note(String(localized: "Add a GitHub token (gear icon) to see your credits."))
            case .loading:
                note(String(localized: "Checking…"))
            case .failed(let message):
                note(message, color: DS.Severity.elevated)
            case .ready(let q, _):
                bar(q.fractionUsed)
                HStack {
                    Text("\(q.used.formatted()) / \(q.included.formatted())")
                        .font(.system(size: 15 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary).monospacedDigit()
                    Spacer()
                    Text(String(format: String(localized: "%@ left"), q.remaining.formatted()))
                        .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                }
                if let reset = q.resetDate { resetLine(reset, timeZone: TimeZone(identifier: "UTC")) }
            }
        }
    }

    // MARK: Claude

    private var claudeSection: some View {
        VStack(alignment: .leading, spacing: 6 * s) {
            sectionTitle("Claude Code")
            if monitor.hasClaudeBudget {
                bar(monitor.claudeBudget.fraction)
                HStack {
                    Text("\(money(monitor.claudeSpent)) / \(money(monitor.claudeLimit))")
                        .font(.system(size: 15 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary).monospacedDigit()
                    Spacer()
                    Text(String(format: String(localized: "%@ left"), money(max(monitor.claudeLimit - monitor.claudeSpent, 0))))
                        .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                }
                resetLine(monitor.claudeResets, asOf: monitor.claudeUpdated)
            } else {
                note(String(localized: "Enter your spending limit (gear icon) to track it."))
            }
            if let c = monitor.claude {
                VStack(spacing: 3 * s) {
                    StatLine(label: String(localized: "Tokens today (this Mac)"), value: TokenFormat.compact(c.today.newTokens))
                    StatLine(label: String(localized: "Tokens this month (this Mac)"), value: TokenFormat.compact(c.month.newTokens))
                }
            }
        }
    }

    // MARK: Pieces

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.Ink.secondary)
    }

    private func note(_ text: String, color: Color = DS.Ink.secondary) -> some View {
        Text(text).font(.system(size: 12 * s, weight: .medium, design: .rounded))
            .foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    private func bar(_ fraction: Double) -> some View {
        let tint = fraction >= 0.9 ? DS.Severity.critical : fraction >= 0.75 ? DS.Severity.elevated : DS.Accent.memory
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.16))
                Capsule().fill(tint).frame(width: max(geo.size.width * fraction, 6 * s))
                    .shadow(color: tint.opacity(0.45), radius: 3)
            }
        }
        .frame(height: 8 * s)
        .accessibilityHidden(true)
    }

    private func resetLine(_ date: Date, asOf: Date? = nil, timeZone: TimeZone? = nil) -> some View {
        let days = ResetCountdown.days(until: date, from: Date())
        var text = String(format: String(localized: "Days until reset: %d (%@)"), days,
                          date.formatted(Date.FormatStyle(timeZone: timeZone ?? .current).month(.abbreviated).day()))
        if timeZone != nil { text += " UTC" }
        if let asOf { text += " · " + String(format: String(localized: "updated %@"), asOf.formatted(.relative(presentation: .named))) }
        return Text(text).font(.system(size: 11 * s, weight: .medium, design: .rounded))
            .foregroundStyle(DS.Ink.tertiary)
    }

    private func money(_ v: Double) -> String {
        "$" + v.formatted(.number.precision(.fractionLength(v < 1000 ? 2 : 0)))
    }
}

private struct AIUsageSettings: View {
    @ObservedObject var monitor: AIUsageMonitor
    @State private var token = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "GitHub Copilot")).font(.headline)
            Text(String(localized: "Paste a GitHub token for the account that holds your Copilot seat. It is kept in your Keychain and only sent to api.github.com. A classic personal access token (ghp_…) works; a fine-grained token is not confirmed to."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                SecureField(monitor.hasToken ? String(localized: "Token saved") : String(localized: "ghp_… or gho_…"), text: $token)
                    .textFieldStyle(.roundedBorder)
                Button(String(localized: "Save")) { monitor.saveToken(token); token = "" }
                    .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                if monitor.hasToken {
                    Button(String(localized: "Remove"), role: .destructive) { monitor.removeToken() }
                }
            }
            Divider()
            Text(String(localized: "Claude spending limit")).font(.headline)
            Text(String(localized: "The balance lives in your Anthropic account, so type it in from your usage page. Token counts below the bar are read from this Mac's logs: they cover this Mac only, count input, output and cache-write tokens (not cache reads), and the month starts at 00:00 UTC, so they will not match Anthropic's own figures."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(String(localized: "Spent (USD)"))
                    TextField("", value: $monitor.claudeSpent, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder).frame(width: 110)
                }
                GridRow {
                    Text(String(localized: "Limit (USD)"))
                    TextField("", value: $monitor.claudeLimit, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder).frame(width: 110)
                }
                GridRow {
                    Text(String(localized: "Resets"))
                    DatePicker("", selection: $monitor.claudeResets, displayedComponents: .date).labelsHidden()
                }
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}

// MARK: - Ollama

/// Whether a local Ollama server is up, and which models it holds in memory.
struct OllamaTile: View {
    @ObservedObject var monitor: OllamaMonitor
    let height: CGFloat
    @Environment(\.dashScale) private var s
    @State private var showingSettings = false

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.gpu, title: "Ollama", icon: "cpu", height: height, trailing: {
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 12 * s, weight: .semibold))
                    .foregroundStyle(DS.Ink.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Ollama settings"))
            .popover(isPresented: $showingSettings, arrowEdge: .bottom) { OllamaSettings(monitor: monitor) }
        }) {
            content
        }
        .task { await monitor.poll() }
    }

    @ViewBuilder
    private var content: some View {
        switch monitor.state {
        case .checking:
            statusLine(color: DS.Ink.tertiary, title: String(localized: "Checking…"), trailing: nil)
        case .notRunning:
            statusLine(color: DS.Ink.tertiary, title: String(localized: "Not running"), trailing: nil)
            Text(String(format: String(localized: "Nothing answered at %@. Start Ollama and this updates within seconds."),
                        monitor.address))
                .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        case .running(let version, let loaded, let installed):
            statusLine(color: DS.Severity.good, title: String(localized: "Running"), trailing: "v\(version)")
            Text(String(localized: "Loaded now"))
                .font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.secondary)
            if loaded.isEmpty {
                Text(String(localized: "No model is loaded. One loads when a request arrives."))
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    VStack(spacing: 6 * s) {
                        ForEach(loaded, id: \.name) { model in row(model, now: context.date) }
                    }
                }
            }
            Spacer(minLength: 0)
            if let installed {
                Text(String(format: String(localized: "Models installed: %d · %@"), installed.count,
                            ByteCountFormatter.string(fromByteCount: Int64(installed.totalBytes), countStyle: .file)))
                    .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.tertiary)
            }
        }
    }

    private func statusLine(color: Color, title: String, trailing: String?) -> some View {
        HStack(spacing: 8 * s) {
            Circle().fill(color).frame(width: 10 * s, height: 10 * s)
                .shadow(color: color.opacity(0.6), radius: 3).accessibilityHidden(true)
            Text(title).font(.system(size: 18 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).monospacedDigit()
            }
        }
    }

    private func row(_ m: OllamaLoadedModel, now: Date) -> some View {
        var parts: [String] = []
        if let p = m.parameterSize { parts.append(p) }
        if let q = m.quantization { parts.append(q) }
        parts.append(ByteCountFormatter.string(fromByteCount: Int64(m.sizeBytes), countStyle: .memory))
        parts.append(String(format: String(localized: "%.0f%% GPU"), m.gpuFraction * 100))
        if let u = OllamaLoadedModel.unload(expiresAt: m.expiresAt, now: now) { parts.append(u.text) }
        return VStack(alignment: .leading, spacing: 2 * s) {
            Text(m.name).font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary).lineLimit(1)
            Text(parts.joined(separator: " · "))
                .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 10 * s).padding(.vertical, 7 * s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10 * s, style: .continuous).fill(DS.Surface.raised.opacity(0.6)))
        .accessibilityElement(children: .combine)
    }
}

private struct OllamaSettings: View {
    @ObservedObject var monitor: OllamaMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ollama").font(.headline)
            Text(String(localized: "Where to look for Ollama. The default is its own local address. The app only reads from it."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(String(localized: "Host"))
                    TextField("127.0.0.1", text: $monitor.host).textFieldStyle(.roundedBorder).frame(width: 160)
                }
                GridRow {
                    Text(String(localized: "Port"))
                    TextField("11434", value: $monitor.port, format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder).frame(width: 80)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .onDisappear { Task { await monitor.refresh() } }
    }
}

// MARK: - Docker

/// Whether a Docker engine is up and what its containers are doing. Read from
/// the engine's own unix socket; nothing is started, stopped or changed.
struct DockerTile: View {
    @ObservedObject var monitor: DockerMonitor
    let height: CGFloat
    @Environment(\.dashScale) private var s
    @State private var showingSettings = false

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.disk, title: "Docker", icon: "shippingbox", height: height, trailing: {
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 12 * s, weight: .semibold))
                    .foregroundStyle(DS.Ink.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Docker settings"))
            .popover(isPresented: $showingSettings, arrowEdge: .bottom) { DockerSettings(monitor: monitor) }
        }) {
            content
        }
        .task { await monitor.poll() }
    }

    @ViewBuilder
    private var content: some View {
        switch monitor.state {
        case .checking:
            statusLine(color: DS.Ink.tertiary, title: String(localized: "Checking…"), trailing: nil)
        case .notFound:
            statusLine(color: DS.Ink.tertiary, title: String(localized: "Docker not found"), trailing: nil)
            note(String(localized: "No Docker socket was found. Start Docker Desktop, Colima or OrbStack and this updates within seconds."))
        case .notRunning(let socket):
            statusLine(color: DS.Severity.elevated, title: String(localized: "Not running"), trailing: nil)
            note(String(format: String(localized: "A Docker socket exists at %@ but the engine did not answer."), socket))
        case .running(let total, let rows):
            statusLine(color: DS.Severity.good, title: String(localized: "Running"),
                       trailing: String(format: String(localized: "Containers: %d"), total))
            if rows.isEmpty {
                note(String(localized: "No containers are running."))
            } else {
                let shown = Array(rows.prefix(capacity))
                VStack(spacing: 6 * s) { ForEach(shown) { row($0) } }
                let hidden = total - shown.count
                if hidden > 0 {
                    Text(String(format: String(localized: "+%d more"), hidden))
                        .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// How many container rows fit: what is left under the header and status line.
    private var capacity: Int { max(1, Int((height - 150 * s) / (40 * s))) }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12 * s, weight: .medium, design: .rounded))
            .foregroundStyle(DS.Ink.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func statusLine(color: Color, title: String, trailing: String?) -> some View {
        HStack(spacing: 8 * s) {
            Circle().fill(color).frame(width: 10 * s, height: 10 * s)
                .shadow(color: color.opacity(0.6), radius: 3).accessibilityHidden(true)
            Text(title).font(.system(size: 18 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).monospacedDigit()
            }
        }
    }

    private func row(_ r: DockerMonitor.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
            VStack(alignment: .leading, spacing: 2 * s) {
                Text(r.name).font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Ink.primary).lineLimit(1)
                Text(r.image).font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).lineLimit(1)
            }
            Spacer(minLength: 4 * s)
            VStack(alignment: .trailing, spacing: 2 * s) {
                Text(r.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "—")
                    .font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Ink.primary)
                Text(ByteCountFormatter.string(fromByteCount: Int64(r.memoryBytes), countStyle: .memory))
                    .font(.system(size: 11 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary)
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DockerSettings: View {
    @ObservedObject var monitor: DockerMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Docker").font(.headline)
            Text(String(localized: "Where to look for the Docker engine. Leave this empty to try the usual places (Docker Desktop, Colima, OrbStack). The app only reads from it."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(String(localized: "Socket path"))
                    TextField("/var/run/docker.sock", text: $monitor.socketOverride)
                        .textFieldStyle(.roundedBorder).frame(width: 220)
                }
            }
        }
        .padding(16)
        .frame(width: 360)
        .onDisappear { Task { await monitor.refresh() } }
    }
}

// MARK: - Cloud accounts

/// Which AWS, Azure and Google Cloud CLI profiles are signed in, read from local
/// config and session-cache files only. Nothing is run or sent anywhere.
struct CloudAccountsTile: View {
    @ObservedObject var monitor: CloudAccountsMonitor
    let height: CGFloat
    @Environment(\.dashScale) private var s

    private static let names: [(CloudProvider, String)] = [(.aws, "AWS"), (.azure, "Azure"), (.gcp, "Google Cloud")]

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.bluetooth, title: String(localized: "Cloud"), icon: "cloud.fill", height: height) {
            content
        }
        .task { await monitor.poll() }
    }

    @ViewBuilder
    private var content: some View {
        switch monitor.state {
        case .checking:
            note(String(localized: "Checking…"))
        case .loaded(let snapshot):
            loaded(snapshot)
        }
    }

    private func loaded(_ snapshot: CloudSnapshot) -> some View {
        let configured = Self.names.filter { snapshot.isConfigured($0.0) }
        let missing = Self.names.filter { !snapshot.isConfigured($0.0) }.map(\.1)
        return TimelineView(.periodic(from: .now, by: 30)) { context in
          let now = context.date
          VStack(alignment: .leading, spacing: 6 * s) {
            // Every profile is listed; when they do not all fit the tile, the list
            // scrolls rather than hiding the rest behind a "+N more".
            ScrollView(.vertical, showsIndicators: false) {
              VStack(alignment: .leading, spacing: 6 * s) {
                ForEach(configured, id: \.1) { provider, name in
                    let all = snapshot.profiles[provider] ?? []
                    header(name, all, now: now)
                    ForEach(all) { row($0, now: now) }
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            if !missing.isEmpty {
                note(String(format: String(localized: "Not configured: %@"), missing.joined(separator: ", ")))
            }
          }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12 * s, weight: .medium, design: .rounded))
            .foregroundStyle(DS.Ink.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func header(_ name: String, _ profiles: [CloudProfile], now: Date) -> some View {
        let active = profiles.filter { if case .active = CloudAccounts.effective($0.session, now: now) { true } else { false } }.count
        return HStack {
            Text(name).font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
            Spacer()
            Text(String(format: String(localized: "%d of %d active"), active, profiles.count))
                .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ p: CloudProfile, now: Date) -> some View {
        let status = statusText(CloudAccounts.effective(p.session, now: now), now: now)
        return HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
            VStack(alignment: .leading, spacing: 2 * s) {
                Text(p.name).font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Ink.primary).lineLimit(1)
                if !p.detail.isEmpty {
                    Text(p.detail).font(.system(size: 11 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4 * s)
            Text(status.text).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(status.color).lineLimit(1).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func statusText(_ session: CloudSession, now: Date) -> (text: String, color: Color) {
        switch session {
        case .active(let until):
            guard let until else { return (String(localized: "Signed in"), DS.Severity.good) }
            let left = CloudAccounts.timeLeft(until: until, now: now)
            let span: String
            switch CloudAccounts.timeLeftFormat(hours: left.hours) {
            case .daysHours: span = String(format: String(localized: "%dd %dh"), left.hours / 24, left.hours % 24)
            case .hoursMinutes: span = String(format: String(localized: "%dh %dm"), left.hours, left.minutes)
            case .minutes: span = String(format: String(localized: "%dm"), max(1, left.minutes))
            }
            return (String(format: String(localized: "%@ left"), span), DS.Severity.good)
        case .expired: return (String(localized: "Expired"), DS.Severity.critical)
        case .noExpiry: return (String(localized: "No expiry info"), DS.Ink.tertiary)
        case .unknown: return (String(localized: "Unknown"), DS.Ink.tertiary)
        }
    }
}

// MARK: - VPN

/// Whether a VPN tunnel is up, and which known VPN clients (GlobalProtect,
/// Netskope) are installed and running. Local only: the app list and the Mac's
/// own network interface list. Nothing is read from the clients and nothing is sent.
struct VPNTile: View {
    @ObservedObject var monitor: VPNMonitor
    let height: CGFloat
    @Environment(\.dashScale) private var s

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.networkUp, title: String(localized: "VPN"),
                 icon: "lock.shield", height: height) {
            content
        }
        .task { await monitor.poll() }
    }

    private var status: VPNStatus {
        VPNSummary.make(installed: monitor.installed, running: monitor.running,
                        tunnels: monitor.tunnels)
    }

    private var content: some View {
        let status = status
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack(spacing: 8 * s) {
                    Circle().fill(status.hasTunnel ? DS.Severity.good : DS.Ink.tertiary)
                        .frame(width: 10 * s, height: 10 * s).accessibilityHidden(true)
                    Text(status.hasTunnel ? String(localized: "Tunnel up") : String(localized: "No VPN tunnel"))
                        .font(.system(size: 18 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary)
                    Spacer()
                }
                .accessibilityElement(children: .combine)
                ForEach(status.tunnels) { t in
                    line(name: t.name, value: t.address, color: DS.Ink.secondary,
                         label: String(localized: "VPN") + ", " + t.name + ", " + t.address)
                }
                if status.clients.isEmpty {
                    Text(String(localized: "No known VPN client is installed."))
                        .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(status.clients) { row in
                        let text = row.isRunning ? String(localized: "Running") : String(localized: "Not running")
                        line(name: row.client.name, value: text,
                             color: row.isRunning ? DS.Severity.good : DS.Ink.tertiary,
                             label: row.client.name + ", " + text)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func line(name: String, value: String, color: Color, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
            Text(name).font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary).lineLimit(1)
            Spacer(minLength: 4 * s)
            Text(value).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(color).lineLimit(1).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}

// MARK: - GitHub

/// The GitHub accounts the GitHub CLI is signed in to, and which one is active,
/// from `gh auth status`. Read-only: it never switches account or reads a token.
struct GitHubTile: View {
    @ObservedObject var monitor: GitHubMonitor
    let height: CGFloat
    @Environment(\.dashScale) private var s

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.cpu, title: "GitHub",
                 icon: "person.2.badge.key", height: height, trailing: {
            Button { Task { await monitor.refresh() } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 12 * s, weight: .semibold))
                    .foregroundStyle(DS.Ink.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Refresh"))
        }) {
            content
        }
        .task { await monitor.poll() }
    }

    @ViewBuilder
    private var content: some View {
        switch monitor.state {
        case .checking:
            note(String(localized: "Checking…"))
        case .notInstalled:
            note(String(localized: "The GitHub CLI (gh) is not installed."))
        case .failed:
            note(String(localized: "Couldn't check"))
        case .loaded(let accounts) where accounts.isEmpty:
            note(String(localized: "No GitHub account is signed in. Run gh auth login."))
        case .loaded(let accounts):
            loaded(accounts)
        }
    }

    private func note(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func loaded(_ accounts: [GitHubAccount]) -> some View {
        let active = accounts.first { $0.isActive }
        let manyHosts = Set(accounts.map(\.host)).count > 1
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack(spacing: 8 * s) {
                    Circle().fill(active.map { $0.isValid ? DS.Severity.good : DS.Severity.critical } ?? DS.Ink.tertiary)
                        .frame(width: 10 * s, height: 10 * s).accessibilityHidden(true)
                    Text(active?.login ?? String(localized: "No active account"))
                        .font(.system(size: 18 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary).lineLimit(1)
                    Spacer()
                }
                .accessibilityElement(children: .combine)
                ForEach(accounts) { a in
                    let name = manyHosts ? a.login + " · " + a.host : a.login
                    let text = !a.isValid ? String(localized: "Token invalid")
                        : a.isActive ? String(localized: "Active") : String(localized: "Not active")
                    HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
                        Text(name).font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.Ink.primary).lineLimit(1)
                        Spacer(minLength: 4 * s)
                        Text(text).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                            .foregroundStyle(!a.isValid ? DS.Severity.critical : a.isActive ? DS.Severity.good : DS.Ink.tertiary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(name + ", " + text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

// MARK: - Home server

/// The distro's logo, drawn in the tile's ink colour. Falls back to nothing if
/// the file is missing.
private struct DistroLogo: View {
    let distro: HomeServerDistro
    let size: CGFloat

    var body: some View {
        if let image = Self.image(distro.logo) {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(DS.Ink.secondary)
                .help(distro.name ?? distro.id)
                .accessibilityLabel(distro.name ?? distro.id)
        }
    }

    private static func image(_ logo: String) -> NSImage? {
        guard let url = Bundle.module.url(forResource: "distro-" + logo, withExtension: "svg")
                ?? Bundle.module.url(forResource: "distro-" + logo, withExtension: "svg", subdirectory: "Distros")
        else { return nil }
        let image = NSImage(contentsOf: url)
        image?.isTemplate = true
        return image
    }
}

/// How a home server is doing, read over SSH and plain HTTP from the host the
/// user sets. Off by default; nothing runs until host and user are valid.
struct HomeServerTile: View {
    @ObservedObject var monitor: HomeServerMonitor
    let height: CGFloat
    /// True in the overlay: also lists everything else the server reported.
    var expanded = false
    @Environment(\.dashScale) private var s
    @State private var showingSettings = false


    private var title: String { monitor.displayName(default: monitor.defaultTitle) }

    var body: some View {
        DashTile(panel: nil, color: DS.Accent.disk, title: title,
                 icon: "server.rack", height: height, trailing: {
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 12 * s, weight: .semibold))
                    .foregroundStyle(DS.Ink.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(String(localized: "Home server settings")): \(title)")
            .popover(isPresented: $showingSettings, arrowEdge: .bottom) { HomeServerSettings(monitor: monitor) }
        }) {
            content
        }
        // Polling pauses while the settings are open (a half-typed host must not
        // be contacted) and a fresh round starts when they close.
        .task(id: showingSettings) { if !showingSettings { await monitor.poll() } }
    }

    @ViewBuilder
    private var content: some View {
        switch monitor.state {
        case .notConfigured:
            note(String(localized: "Set the host, user and key in the tile's settings. Nothing is requested until you do."))
            Spacer(minLength: 0)
        case .checking:
            note(String(localized: "Checking…"))
            Spacer(minLength: 0)
        case .failed(let failure):
            failureLine(failure)
            Spacer(minLength: 0)
        case .loaded(let snapshot):
            loaded(snapshot)
        }
    }

    private func loaded(_ snapshot: HomeServerMonitor.Snapshot) -> some View {
        let reading = snapshot.reading
        let containers = reading.map { HomeServerRules.orderedContainers($0.containers) } ?? []
        // Everything is listed; when it does not all fit the tile, it scrolls
        // rather than hiding the rest behind a "+N more".
        return ScrollView(.vertical, showsIndicators: false) {
          VStack(alignment: .leading, spacing: 6 * s) {
            if let failure = snapshot.failure { failureLine(failure) }
            if let reading { overview(reading) }
            if expanded, let reading { expandedDetails(reading) }
            if !snapshot.services.isEmpty {
                sectionHeader(String(localized: "Services"), trailing: nil)
                ForEach(snapshot.services) { serviceRow($0) }
            }
            if let reading, !containers.isEmpty {
                let running = reading.containers.filter { $0.state == .running }.count
                sectionHeader(String(localized: "Containers"),
                              trailing: String(format: String(localized: "%d of %d running"), running, reading.containers.count))
                ForEach(containers) { containerRow($0) }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func expandedDetails(_ r: HomeServerReading) -> some View {
        let d = r.details
        func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .binary) }
        var rows: [(String, String)] = []
        if let os = d.osName { rows.append((String(localized: "System"), os)) }
        if let k = d.kernel { rows.append((String(localized: "Kernel"), k)) }
        if let cpu = d.cpuModel, !cpu.isEmpty { rows.append((String(localized: "Processor"), cpu)) }
        rows.append((String(localized: "Cores"), "\(r.cores)"))
        if let l5 = d.load5, let l15 = d.load15 {
            rows.append((String(localized: "Load 1 / 5 / 15 min"), String(format: "%.2f / %.2f / %.2f", r.load1, l5, l15)))
        }
        rows.append((String(localized: "Memory"), String(format: String(localized: "%@ used of %@"),
                     bytes(r.memoryTotalBytes - r.memoryAvailableBytes), bytes(r.memoryTotalBytes))))
        if d.swapTotalBytes > 0 {
            rows.append((String(localized: "Swap"), String(format: String(localized: "%@ used of %@"),
                         bytes(d.swapUsedBytes), bytes(d.swapTotalBytes))))
        }
        if !d.addresses.isEmpty { rows.append((String(localized: "Addresses"), d.addresses.joined(separator: ", "))) }
        for disk in monitor.diskPreferences.rows(for: r.disks) {
            rows.append((String(format: String(localized: "Disk %@"), disk.label),
                         String(format: String(localized: "%@ used of %@"), bytes(disk.usedBytes), bytes(disk.totalBytes))))
        }
        return VStack(alignment: .leading, spacing: 4 * s) {
            sectionHeader(String(localized: "Details"), trailing: nil)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
                    Text(row.0).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Ink.secondary).lineLimit(1)
                    Spacer(minLength: 4 * s)
                    Text(row.1).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Ink.primary).monospacedDigit()
                        .multilineTextAlignment(.trailing).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            if !d.sensors.isEmpty {
                sectionHeader(String(localized: "Temperatures"), trailing: nil)
                ForEach(d.sensors) { sensor in
                    rowLine(name: sensor.name, text: String(format: "%.0f °C", sensor.celsius),
                            color: Self.color(HomeServerRules.severity(temperatureC: sensor.celsius)),
                            label: sensor.name + ", " + String(format: "%.0f °C", sensor.celsius))
                }
            }
            historySection
        }
    }

    /// Recent load, memory and temperature, from the readings taken since the
    /// tile started (nothing is stored). Shown once there are two points to join.
    @ViewBuilder
    private var historySection: some View {
        let h = monitor.history
        if h.loadSeries.count >= 2 {
            sectionHeader(String(localized: "History"),
                          trailing: String(format: String(localized: "last %d min"),
                                           max(1, Int((Double(h.count) * 0.5).rounded()))))
            historyChart(String(localized: "CPU load per core"), values: h.loadSeries, color: DS.Accent.cpu,
                         fixedMax: nil, format: { String(format: "%.2f", $0) })
            historyChart(String(localized: "Memory"), values: h.memorySeries, color: DS.Accent.memory,
                         fixedMax: 1, format: { String(format: "%.0f%%", $0 * 100) })
            if h.temperatureSeries.count >= 2 {
                historyChart(String(localized: "Temperature"), values: h.temperatureSeries,
                             color: DS.Accent.temperature, fixedMax: nil, format: { String(format: "%.0f °C", $0) })
            }
        }
    }

    private func historyChart(_ title: String, values: [Double], color: Color, fixedMax: Double?,
                              format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 2 * s) {
            HStack {
                Text(title).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary)
                Spacer()
                Text(format(values.last ?? 0)).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Ink.primary).monospacedDigit()
            }
            MetricChart(values: values, fixedMax: fixedMax, showAxes: false, showGridLines: true,
                        fillFrame: true, color: color, style: .area,
                        accessibilityDescription: title + ", " + format(values.last ?? 0),
                        valueFormatter: format)
                .frame(height: 44 * s)
        }
    }

    private func overview(_ r: HomeServerReading) -> some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            HStack(spacing: 6 * s) {
                if let distro = r.distro { DistroLogo(distro: distro, size: 16 * s) }
                Text(r.hostname).font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Ink.primary).lineLimit(1)
                Spacer(minLength: 4)
                Text(String(format: String(localized: "Up %@"), Self.uptimeText(r.uptimeSeconds)))
                    .font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            metric(String(localized: "CPU"), fraction: r.loadPerCore / 2,
                   text: String(format: String(localized: "Load %.2f per core"), r.loadPerCore),
                   severity: HomeServerRules.severity(loadPerCore: r.loadPerCore))
            metric(String(localized: "Memory"), fraction: r.memoryUsedFraction,
                   text: String(format: "%.0f%%", r.memoryUsedFraction * 100),
                   severity: HomeServerRules.severity(memoryUsedFraction: r.memoryUsedFraction))
            let diskRows = monitor.diskPreferences.rows(for: r.disks)
            ForEach(diskRows) { disk in
                metric(r.disks.count > 1 ? disk.label : (monitor.diskPreferences.customName(for: disk.mount) ?? String(localized: "Disk")), fraction: disk.usedFraction,
                       text: String(format: "%.0f%%", disk.usedFraction * 100),
                       severity: HomeServerRules.severity(diskUsedFraction: disk.usedFraction))
            }
            if let t = r.temperatureC {
                metric(String(localized: "Temperature"), fraction: t / 100,
                       text: String(format: "%.0f °C", t),
                       severity: HomeServerRules.severity(temperatureC: t))
            } else {
                metric(String(localized: "Temperature"), fraction: 0, text: "—", severity: nil)
            }
        }
    }

    private func metric(_ label: String, fraction: Double, text: String, severity: HomeServerSeverity?) -> some View {
        let color = severity.map(Self.color) ?? DS.Ink.tertiary
        return HStack(spacing: 8 * s) {
            Text(label).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary).frame(width: 78 * s, alignment: .leading).lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Ink.tertiary.opacity(0.2))
                    Capsule().fill(color).frame(width: g.size.width * CGFloat(min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 5 * s)
            .accessibilityHidden(true)
            Text(text).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(color == DS.Ink.tertiary ? DS.Ink.primary : color)
                .lineLimit(1).monospacedDigit().fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 70 * s, alignment: .trailing).layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label + ", " + text)
    }

    private func sectionHeader(_ title: String, trailing: String?) -> some View {
        HStack {
            Text(title).font(.system(size: 14 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                    .foregroundStyle(DS.Ink.secondary).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func serviceRow(_ r: HomeServerMonitor.ServiceResult) -> some View {
        let text: String
        let color: Color
        switch r.check {
        case .up(let ms, let version):
            var parts = [String(localized: "Up"), String(format: String(localized: "%d ms"), ms)]
            if let version, !version.isEmpty { parts.append(version) }
            text = parts.joined(separator: " · ")
            color = DS.Severity.good
        case .down:
            text = String(localized: "Down")
            color = DS.Severity.critical
        }
        return rowLine(name: r.service.name, text: text, color: color,
                       label: String(localized: "Services") + ", " + r.service.name + ", " + text)
    }

    private func containerRow(_ c: HomeServerContainer) -> some View {
        let problem = c.state != .running || c.health == .unhealthy
        let color = problem ? DS.Severity.elevated : DS.Ink.secondary
        return rowLine(name: expanded ? c.name + " · " + c.image : c.name, text: c.status, color: color,
                       label: String(localized: "Containers") + ", " + c.name + ", " + c.status)
    }

    private func rowLine(name: String, text: String, color: Color, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
            Text(name).font(.system(size: 13 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Ink.primary).lineLimit(1)
            Spacer(minLength: 4 * s)
            Text(text).font(.system(size: 12 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(color).lineLimit(1).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }

    private func failureLine(_ failure: SSHRunner.Failure) -> some View {
        let text: String
        switch failure {
        case .hostKeyUnknown: text = String(localized: "Connect to this host once from Terminal to trust its key.")
        case .authFailed: text = String(localized: "The server refused the key. Check the user and key path in the tile's settings.")
        case .unreachable: text = String(localized: "The server could not be reached.")
        case .timedOut: text = String(localized: "The server did not answer in time.")
        case .keyNotFound: text = String(localized: "Key file not found. Check the key path in the tile's settings.")
        case .other: text = String(localized: "The server's status could not be read. Check the settings.")
        }
        return HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.Severity.elevated)
                .font(.system(size: 12 * s)).accessibilityHidden(true)
            Text(text).font(.system(size: 12 * s, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Ink.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12 * s, weight: .medium, design: .rounded))
            .foregroundStyle(DS.Ink.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func color(_ severity: HomeServerSeverity) -> Color {
        switch severity {
        case .good: DS.Severity.good
        case .elevated: DS.Severity.elevated
        case .critical: DS.Severity.critical
        }
    }

    private static func uptimeText(_ seconds: Int) -> String {
        let minutes = max(seconds, 0) / 60, hours = minutes / 60, days = hours / 24
        if days > 0 { return String(format: String(localized: "%dd %dh"), days, hours % 24) }
        if hours > 0 { return String(format: String(localized: "%dh %dm"), hours, minutes % 60) }
        return String(format: String(localized: "%dm"), max(1, minutes))
    }
}

private struct HomeServerSettings: View {
    @ObservedObject var monitor: HomeServerMonitor

    private var seenDisks: [HomeServerDisk] {
        if case .loaded(let snap) = monitor.state, let r = snap.reading { return r.disks }
        return []
    }

    @ViewBuilder
    private var disksSection: some View {
        Divider()
        Text(String(localized: "Disks")).font(.subheadline.weight(.semibold))
        let mounts = monitor.diskPreferences.knownMounts(present: seenDisks)
        if mounts.isEmpty {
            Text(String(localized: "Disks appear here after the first successful check."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(mounts, id: \.mount) { item in
                        HStack(spacing: 8) {
                            Toggle(String(localized: "Show"), isOn: Binding(
                                get: { !monitor.diskPreferences.isHidden(item.mount) },
                                set: { monitor.diskPreferences.setHidden(!$0, for: item.mount) }))
                                .toggleStyle(.checkbox).labelsHidden()
                                .accessibilityLabel("\(String(localized: "Show")): \(item.mount)")
                            Text(item.mount).font(.system(size: 11, design: .monospaced)).lineLimit(1)
                                .truncationMode(.middle).frame(width: 130, alignment: .leading)
                            TextField(String(localized: "Name"), text: Binding(
                                get: { monitor.diskPreferences.names[item.mount] ?? "" },
                                set: { monitor.diskPreferences.setName($0, for: item.mount) }))
                                .textFieldStyle(.roundedBorder)
                        }
                        .opacity(item.isPresent ? 1 : 0.5)
                        .help(item.isPresent ? item.mount : String(localized: "Not mounted right now"))
                    }
                }
            }
            .frame(maxHeight: 130)
            Text(String(localized: "A disk you hide is left out of the tile. Disks that are not mounted right now are remembered."))
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(monitor.displayName(default: monitor.defaultTitle)).font(.headline)
            Text(String(localized: "Connects only to the host you set, with your SSH key, and only reads. It never changes anything on the server and stores no password."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(String(localized: "Name"))
                    TextField(monitor.defaultTitle, text: $monitor.name).textFieldStyle(.roundedBorder).frame(width: 240)
                }
                GridRow {
                    Text(String(localized: "Host"))
                    TextField("192.168.1.10", text: $monitor.host).textFieldStyle(.roundedBorder).frame(width: 240)
                }
                GridRow {
                    Text(String(localized: "User"))
                    TextField("alex", text: $monitor.user).textFieldStyle(.roundedBorder).frame(width: 240)
                }
                GridRow {
                    Text(String(localized: "Key path"))
                    TextField("~/.ssh/id_ed25519", text: $monitor.keyPath).textFieldStyle(.roundedBorder).frame(width: 240)
                }
                GridRow(alignment: .top) {
                    Text(String(localized: "Services"))
                    VStack(alignment: .leading, spacing: 4) {
                        TextEditor(text: $monitor.servicesText)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 240, height: 70)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
                            .overlay(alignment: .topLeading) {
                                if monitor.servicesText.isEmpty {
                                    Text("Plex | http://192.168.1.10:32400/identity")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.tertiary).padding(6).allowsHitTesting(false)
                                }
                            }
                        Text(String(localized: "One per line: Name | URL. Only addresses on the host above are checked."))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            disksSection
        }
        .padding(16)
        .frame(width: 380)
    }
}
