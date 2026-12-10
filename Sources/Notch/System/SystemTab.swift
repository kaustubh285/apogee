import AppKit
import SwiftUI

struct SystemTab: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                MetricTile(
                    title: "CPU",
                    value: percent(monitor.cpu),
                    detail: nil,
                    history: monitor.cpuHistory,
                    tint: .cyan
                )
                MetricTile(
                    title: "Memory",
                    value: percent(monitor.memory?.fraction ?? 0),
                    detail: monitor.memory.map { "\(bytes($0.used)) of \(bytes($0.total))" },
                    history: monitor.memoryHistory,
                    tint: memoryTint
                )
                MetricTile(
                    title: "Network",
                    value: "↓ \(rate(monitor.network.downBytesPerSec))",
                    detail: "↑ \(rate(monitor.network.upBytesPerSec))",
                    history: monitor.downHistory,
                    tint: .green,
                    normalize: true
                )
                BatteryTile(battery: monitor.battery)
            }
            .frame(height: 62)

            HStack(alignment: .top, spacing: 8) {
                Section(title: "Top CPU") { ProcessList(monitor: monitor) }
                Section(title: "Listening ports") { PortList(monitor: monitor) }
                Section(title: "Connections") { ConnectionsList(monitor: monitor) }
            }
        }
        .onAppear { monitor.setDetailActive(true) }
        .onDisappear { monitor.setDetailActive(false) }
    }

    private var memoryTint: Color {
        switch monitor.memory?.pressureLevel ?? 1 {
        case 4: .red
        case 2: .orange
        default: .purple
        }
    }
}

// MARK: Tiles

private struct MetricTile: View {
    let title: String
    let value: String
    let detail: String?
    let history: [Double]
    let tint: Color
    var normalize = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Sparkline(values: history, normalize: normalize)
                .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            Sparkline(values: history, normalize: normalize, closed: false)
                .stroke(tint.opacity(0.9), lineWidth: 1.2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                Text(value).font(.system(size: 14, weight: .semibold).monospacedDigit())
                if let detail {
                    Text(detail).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(7)
        }
        .tileBackground()
    }
}

private struct BatteryTile: View {
    let battery: BatteryInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Battery").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            if let battery {
                HStack(spacing: 4) {
                    Image(systemName: symbol(battery))
                        .foregroundStyle(battery.percent <= 20 && !battery.onAC ? .red : .white)
                    Text("\(battery.percent)%").font(.system(size: 14, weight: .semibold).monospacedDigit())
                }
                Text(status(battery)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                if let cycles = battery.cycleCount {
                    let health = battery.health.map { " · \(Int(($0 * 100).rounded()))% health" } ?? ""
                    Text("\(cycles) cycles\(health)").font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
                }
            } else {
                Text("No battery").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .tileBackground()
    }

    private func symbol(_ b: BatteryInfo) -> String {
        if b.isCharging { return "battery.100percent.bolt" }
        switch b.percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private func status(_ b: BatteryInfo) -> String {
        if b.isCharged || (b.onAC && !b.isCharging) { return "On power" }
        let time = b.minutesRemaining.map { String(format: "%d:%02d", $0 / 60, $0 % 60) }
        if b.isCharging { return time.map { "\($0) to full" } ?? "Charging" }
        return time.map { "\($0) left" } ?? "Calculating…"
    }
}

// MARK: Lists

private struct ProcessList: View {
    @ObservedObject var monitor: SystemMonitor
    @StateObject private var confirm = KillConfirmation()

    var body: some View {
        if monitor.topProcesses.isEmpty {
            EmptyRow(text: "Loading…")
        }
        ForEach(monitor.topProcesses) { process in
            HStack(spacing: 4) {
                Text(process.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
                Text(String(format: "%.0f%%", process.cpuPercent))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                KillButton(target: process.identity, confirm: confirm, monitor: monitor)
            }
            .font(.system(size: 11))
        }
        if let message = confirm.message { EmptyRow(text: message) }
    }
}

private struct PortList: View {
    @ObservedObject var monitor: SystemMonitor
    @StateObject private var confirm = KillConfirmation()

    var body: some View {
        if monitor.ports.isEmpty {
            EmptyRow(text: "Nothing listening")
        }
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(monitor.ports) { port in
                    HStack(spacing: 4) {
                        Button {
                            if let url = URL(string: "http://localhost:\(port.port)") { NSWorkspace.shared.open(url) }
                        } label: {
                            Text(":\(port.port)").monospacedDigit().underline(false)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.cyan)
                        .help("Open http://localhost:\(port.port)")
                        Text(port.command).lineLimit(1).truncationMode(.tail).foregroundStyle(.white.opacity(0.6))
                        if !port.isLocalOnly {
                            Image(systemName: "globe").font(.system(size: 8)).foregroundStyle(.orange)
                                .help("Listening on all interfaces, not just localhost")
                        }
                        Spacer(minLength: 2)
                        KillButton(target: port.identity, confirm: confirm, monitor: monitor)
                    }
                    .font(.system(size: 11))
                }
            }
        }
        if let message = confirm.message { EmptyRow(text: message) }
    }
}

private struct ConnectionsList: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(symbol: wifiSymbol, text: wifiText)
            // When the audio output is itself a Bluetooth device (e.g. headphones), show it once,
            // in the Bluetooth list, marked as the output.
            if let audio = monitor.audioOutput, outputDevice == nil {
                row(symbol: audio.symbol, text: audio.name)
            }
            if !monitor.bluetoothOn {
                row(symbol: "antenna.radiowaves.left.and.right.slash", text: "Bluetooth off", dim: true)
            } else if monitor.bluetoothDevices.isEmpty {
                row(symbol: "antenna.radiowaves.left.and.right", text: "No Bluetooth devices", dim: true)
            } else {
                ForEach(monitor.bluetoothDevices) { device in
                    row(symbol: device.symbol, text: device.name, isOutput: device == outputDevice)
                }
            }
        }
    }

    private var wifiSymbol: String {
        guard let wifi = monitor.wifi, wifi.connected else { return "wifi.slash" }
        return "wifi"
    }

    private var wifiText: String {
        guard let wifi = monitor.wifi else { return "No Wi-Fi" }
        guard wifi.connected else { return wifi.quality }
        let name = wifi.ssid.map { "\($0) · " } ?? ""
        return "\(name)\(wifi.quality) (\(wifi.rssi) dBm)"
    }

    /// The Bluetooth device that is also the current audio output, matched by name.
    private var outputDevice: BluetoothDeviceInfo? {
        guard let output = monitor.audioOutput?.name else { return nil }
        return monitor.bluetoothDevices.first { $0.name == output }
    }

    private func row(symbol: String, text: String, dim: Bool = false, isOutput: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).frame(width: 14)
            Text(text).lineLimit(1).truncationMode(.tail)
            if isOutput {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
                    .help("Current audio output")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(dim ? 0.45 : 0.9))
    }
}

// MARK: Kill with confirmation

/// Kill is a two-step action: the first click arms it (turns red), the second within 3 s sends SIGTERM.
@MainActor
private final class KillConfirmation: ObservableObject {
    @Published var armed: ProcessIdentity?
    @Published var message: String?
    private var resetWork: DispatchWorkItem?

    func tap(_ target: ProcessIdentity, monitor: SystemMonitor) {
        resetWork?.cancel()
        if armed == target {
            armed = nil
            switch ProcessReaders.terminate(target) {
            case .sent: message = nil
            case .notPermitted: message = "Not permitted (another user's process)"
            case .exited: message = "That process already exited"
            case .failed: message = "Couldn't stop that process"
            }
            monitor.refreshDetailSoon()
        } else {
            armed = target
            message = nil
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.armed = nil
                self?.message = nil
            }
        }
        resetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
}

private struct KillButton: View {
    /// nil when the process couldn't be identified (e.g. it exited); the button is disabled.
    let target: ProcessIdentity?
    @ObservedObject var confirm: KillConfirmation
    let monitor: SystemMonitor

    var body: some View {
        let armed = target != nil && confirm.armed == target
        Button {
            if let target { confirm.tap(target, monitor: monitor) }
        } label: {
            Image(systemName: armed ? "xmark.circle.fill" : "xmark.circle")
                .foregroundStyle(armed ? .red : .white.opacity(0.35))
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .help(armed ? "Click again to quit (SIGTERM)" : "Quit process")
    }
}

// MARK: Building blocks

private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            content
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .tileBackground()
    }
}

private struct EmptyRow: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
    }
}

/// Area/line chart of recent values. Values are 0...1 unless `normalize` scales to the window's max.
struct Sparkline: Shape {
    let values: [Double]
    var normalize = false
    var closed = true

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let maxValue = normalize ? max(values.max() ?? 1, 1) : 1
        let step = rect.width / CGFloat(SystemMonitor.historyLength - 1)
        // Right-align so new samples enter from the right.
        let startX = rect.maxX - step * CGFloat(values.count - 1)
        func point(_ i: Int) -> CGPoint {
            let v = min(max(values[i] / maxValue, 0), 1)
            return CGPoint(x: startX + step * CGFloat(i), y: rect.maxY - CGFloat(v) * rect.height * 0.85)
        }
        path.move(to: point(0))
        for i in 1..<values.count { path.addLine(to: point(i)) }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: startX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

private extension View {
    func tileBackground() -> some View {
        background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: Formatting

private func percent(_ fraction: Double) -> String {
    "\(Int((fraction * 100).rounded()))%"
}

private func bytes(_ value: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
}

private func rate(_ bytesPerSec: Double) -> String {
    switch bytesPerSec {
    case ..<1_000: return "\(Int(bytesPerSec)) B/s"
    case ..<1_000_000: return String(format: "%.0f KB/s", bytesPerSec / 1_000)
    default: return String(format: "%.1f MB/s", bytesPerSec / 1_000_000)
    }
}
