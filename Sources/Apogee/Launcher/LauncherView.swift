import AppKit
import ApogeeCore
import SwiftUI

/// Drives the open and close motion from the design: open is a 120 ms fade with a scale from 0.97,
/// close a faster 90 ms fade to 0.99. Reduce Motion swaps every transform for a 60 ms fade.
@MainActor
final class LauncherPresentation: ObservableObject {
    enum Phase { case entering, shown, leaving }

    @Published var phase: Phase = .entering
    /// Used by the welcome card, which has its own simpler show and hide.
    @Published var isShown = false
    /// Bumped on every open so the field grabs the caret again.
    @Published var focusTick = 0
    /// The selection highlight slides between rows (70 ms). Held keys skip the slide.
    @Published var slide = true

    var opacity: Double { phase == .shown ? 1 : 0 }
    var scale: CGFloat {
        switch phase { case .entering: 0.97; case .shown: 1; case .leaving: 0.99 }
    }
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var animation: Animation {
        if Self.reduceMotion { return .easeOut(duration: 0.06) }
        return .easeOut(duration: phase == .leaving ? 0.09 : 0.12)
    }
}

/// Sizes from the design. The panel height is computed from the results with the same numbers
/// the view lays out with, so the window and its content always agree.
enum LauncherMetrics {
    static let width: CGFloat = 680
    static let fieldHeight: CGFloat = 64
    static let rowHeight: CGFloat = 48
    static let headerHeight: CGFloat = 30
    static let cardHeight: CGFloat = 132
    static let noMatchHeight: CGFloat = 76
    static let footerHeight: CGFloat = 36
    static let rowSpacing: CGFloat = 2
    static let corner: CGFloat = 16

    /// Rows with a slider are taller (56) and rows with a button a little (52), as in the design.
    static func rowHeight(for result: SearchResult) -> CGFloat {
        if result.slider != nil { return 56 }
        if result.accessories.contains(where: { if case .pill = $0 { true } else if case .badge = $0 { true } else { false } }) { return 52 }
        return rowHeight
    }

    /// One entry in the rows list: a section header or a result row, with its place in the list.
    struct Item {
        enum Kind { case header(String), row(Int) }   // Int: index into the results
        let kind: Kind
        let y: CGFloat
        let height: CGFloat
    }

    /// Where everything in the rows list sits. The list is a column with 2 pt gaps.
    static func listItems(for results: [SearchResult], noMatches: Bool) -> (items: [Item], height: CGFloat) {
        var items: [Item] = []
        var y: CGFloat = noMatches ? noMatchHeight : 0
        var previous: String?
        for (index, result) in results.enumerated() where result.style != .card {
            if let section = result.section, section != previous {
                items.append(Item(kind: .header(section), y: y, height: headerHeight))
                y += headerHeight + rowSpacing
            }
            previous = result.section
            let h = rowHeight(for: result)
            items.append(Item(kind: .row(index), y: y, height: h))
            y += h + rowSpacing
        }
        return (items, items.isEmpty ? 0 : y - rowSpacing)
    }

    static func height(for results: [SearchResult], noMatches: Bool = false) -> CGFloat {
        guard !results.isEmpty else { return fieldHeight + 1 }
        var total = fieldHeight + 1 + footerHeight + 1

        let cards = results.filter { $0.style == .card }
        if !cards.isEmpty {
            total += 10 + CGFloat(cards.count) * cardHeight + CGFloat(cards.count - 1) * 8
        }
        let list = listItems(for: results, noMatches: noMatches)
        if !list.items.isEmpty { total += 16 + list.height }
        return total
    }
}

struct LauncherView: View {
    @ObservedObject var model: SearchViewModel
    @ObservedObject var presentation: LauncherPresentation
    @ObservedObject var sensors: SensorMonitor
    @ObservedObject var claude: ClaudeMonitor
    let monitor: SystemMonitor
    @ObservedObject var prefs: SettingsModel
    @FocusState private var fieldFocused: Bool

    private var reduceMotion: Bool { LauncherPresentation.reduceMotion }

    var body: some View {
        let height = LauncherMetrics.height(for: model.results, noMatches: model.hasNoMatches)
        VStack(spacing: 0) {
            field
            Rectangle().fill(LauncherTheme.hairline).frame(height: 1)

            if !model.results.isEmpty {
                let cards = model.results.filter { $0.style == .card }
                if !cards.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(cards) { result in
                            QuickAnswerCard(result: result, confirmation: model.confirmation)
                                .onTapGesture { model.runPrimary() }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                }
                // Only when there are rows: an empty list's padding would push the footer out.
                if model.results.contains(where: { $0.style != .card }) { resultList }
                Spacer(minLength: 0)
                footer
            }
        }
        .frame(width: LauncherMetrics.width, height: height, alignment: .top)
        // Results change: the panel height eases to fit (100 ms); rows swap in place.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: height)
        .background(
            ZStack {
                VisualEffect()
                LauncherTheme.panelFill
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: LauncherMetrics.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LauncherMetrics.corner, style: .continuous)
                .strokeBorder(LauncherTheme.border, lineWidth: 1)
        )
        .foregroundStyle(LauncherTheme.text)
        .opacity(presentation.opacity)
        .scaleEffect(reduceMotion ? 1 : presentation.scale, anchor: .top)
        .animation(presentation.animation, value: presentation.phase)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: presentation.focusTick) { _, _ in fieldFocused = true }
        .onAppear { fieldFocused = true }
    }

    // MARK: Pieces

    private var field: some View {
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(LauncherTheme.text2)
                .frame(width: 20, height: 20)
            TextField("", text: $model.query,
                      prompt: Text("Search apps, calculate, convert").foregroundStyle(LauncherTheme.text3))
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .tint(LauncherTheme.accent)
                .focused($fieldFocused)
                .autocorrectionDisabled()
            if model.query.isEmpty {
                if prefs.value.showFieldStats {
                // Room on the right of the empty field: the date and the battery, at a glance.
                FieldStats(monitor: monitor)
                }
            } else {
                KeyChip(text: "esc", subtle: true)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: LauncherMetrics.fieldHeight)
    }

    private var resultList: some View {
        let layout = LauncherMetrics.listItems(for: model.results, noMatches: model.hasNoMatches)
        let selected = layout.items.first { if case .row(let i) = $0.kind { i == model.selection } else { false } }
        let armedSelected = model.armedID != nil && model.armedID == model.selectedResult?.id
        return ZStack(alignment: .topLeading) {
            // One highlight that slides to the selected row, instead of each row painting its own.
            if let selected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LauncherTheme.rowSelected)
                    .frame(height: selected.height)
                    .offset(y: selected.y)
                    .opacity(armedSelected ? 0 : 1)
                    .animation(presentation.slide && !reduceMotion ? .easeOut(duration: 0.07) : nil, value: selected.y)
            }
            VStack(spacing: LauncherMetrics.rowSpacing) {
                if model.hasNoMatches {
                    NoMatchesNotice(query: model.query)
                }
                ForEach(Array(layout.items.enumerated()), id: \.offset) { _, item in
                    switch item.kind {
                    case .header(let title):
                        SectionHeader(title: title)
                    case .row(let index):
                        let result = model.results[index]
                        ResultRow(result: result, selected: index == model.selection,
                                  armed: model.armedID == result.id,
                                  onSlider: { model.refresh(keepSelection: true) })
                            .onHover { if $0 { presentation.slide = true; model.select(index) } }
                            .onTapGesture { model.select(index); model.runPrimary() }
                    }
                }
            }
        }
        .padding(8)
        .opacity(model.confirmation == nil ? 1 : 0.5)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(LauncherTheme.hairline).frame(height: 1)
            HStack(spacing: 14) {
                ForEach(Array(model.footerKeys.enumerated()), id: \.offset) { _, hint in
                    HStack(spacing: 6) {
                        KeyChip(text: hint.key)
                        Text(hint.label)
                    }
                }
                Spacer()
                // The same story as the notch: a clay spark when Claude needs you or has finished.
                if let text = claude.footerText {
                    HStack(spacing: 6) {
                        ClaudeSpark().fill(LauncherTheme.clay).frame(width: 11, height: 11)
                            .shadow(color: LauncherTheme.clay.opacity(0.8), radius: 3)
                        Text(verbatim: text).lineLimit(1).foregroundStyle(LauncherTheme.clay)
                    }
                }
                // A live signal, as in the design: a glowing dot and who is using the mic or camera.
                if prefs.value.micCameraIndicators, let signal = sensors.signalText, let palette = sensors.palette {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 7, height: 7)
                            .shadow(color: palette.accent.opacity(0.9), radius: 4)
                        Text(verbatim: signal).lineLimit(1)
                    }
                }
                if prefs.value.showFooterStats { FooterStats(monitor: monitor) }
            }
            .font(.system(size: 11))
            .foregroundStyle(LauncherTheme.text2)
            .padding(.horizontal, 16)
            .frame(height: LauncherMetrics.footerHeight)
        }
    }
}

// MARK: Stats

/// Date and battery in the empty field's right side. Its own view, so the 1.5 s samples redraw only this.
private struct FieldStats: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        HStack(spacing: 12) {
            Text(Date.now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            if let battery = monitor.battery {
                HStack(spacing: 6) {
                    BatteryGlyph(fraction: Double(battery.percent) / 100)
                    Text("\(battery.isCharging ? "⚡ " : "")\(battery.percent)%").monospacedDigit()
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(LauncherTheme.text3)
    }
}

/// CPU and memory at the right end of the footer.
private struct FooterStats: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        HStack(spacing: 12) {
            Text("CPU \(monitor.cpuText)")
            Text("Mem \(monitor.memoryText)")
        }
        .monospacedDigit()
        .foregroundStyle(LauncherTheme.text3)
        .lineLimit(1)
    }
}

// MARK: Quick answer card

private struct QuickAnswerCard: View {
    let result: SearchResult
    let confirmation: String?

    var body: some View {
        let copied = confirmation != nil
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                if let label = result.label {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.24)
                        .foregroundStyle(LauncherTheme.text2)
                }
                Text(result.title)
                    .font(.system(size: 48, weight: .light).monospacedDigit())
                    .tracking(-0.96)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(height: 54, alignment: .leading)
                if let detail = result.subtitle {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(LauncherTheme.text2)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                if !result.primary.title.isEmpty {
                    // The chip crossfades to the accent with a check (100 ms), then the panel closes.
                    Text(copied ? "✓ Copied" : "↵ \(result.primary.title)")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(copied ? LauncherTheme.accent : LauncherTheme.chip))
                        .foregroundStyle(copied ? LauncherTheme.onAccent : LauncherTheme.text)
                }
                if let foot = result.footnote {
                    Text(foot)
                        .font(.system(size: 11))
                        .foregroundStyle(LauncherTheme.text3)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 22)
        .frame(height: LauncherMetrics.cardHeight)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LauncherTheme.card))
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.1), value: copied)
    }
}

// MARK: Rows

private struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.66)
            .foregroundStyle(LauncherTheme.text3)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: LauncherMetrics.headerHeight, alignment: .bottomLeading)
    }
}

private struct NoMatchesNotice: View {
    let query: String

    var body: some View {
        VStack(spacing: 4) {
            Text("No apps match “\(query.trimmingCharacters(in: .whitespaces))”")
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
            Text("Try fewer letters, or search the web")
                .font(.system(size: 12))
                .foregroundStyle(LauncherTheme.text2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: LauncherMetrics.noMatchHeight - LauncherMetrics.rowSpacing)
    }
}

private struct ResultRow: View {
    let result: SearchResult
    let selected: Bool
    var armed = false
    var onSlider: () -> Void = {}

    private var subtitle: String? {
        // An armed risky action says what the next ↵ will do.
        if armed, let message = result.primary.armMessage ?? result.secondary?.armMessage { return message }
        return result.subtitle
    }

    var body: some View {
        HStack(spacing: 12) {
            ResultIcon(icon: result.icon)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(result.title)
                    .font(.system(size: 14, weight: .medium))
                    .frame(height: 20)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(armed ? Color.red : LauncherTheme.text2)
                        .frame(height: 16)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ForEach(Array(result.accessories.enumerated()), id: \.offset) { _, accessory in
                AccessoryView(accessory: accessory, onSlider: onSlider)
            }
            if selected, result.accessories.isEmpty, !result.primary.title.isEmpty {
                KeyChip(text: "↵ \(result.primary.title)", wide: true)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: LauncherMetrics.rowHeight(for: result))
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(armed ? Color.red.opacity(0.16) : .clear))
        .contentShape(Rectangle())
    }
}

/// The controls from the design's command rows: slider, value, battery and a verb button.
private struct AccessoryView: View {
    let accessory: SearchAccessory
    let onSlider: () -> Void

    var body: some View {
        switch accessory {
        case .slider(let spec):
            VolumeSlider(spec: spec, onChange: onSlider)
        case .value(let text):
            Text(text)
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .frame(minWidth: 40, alignment: .trailing)
        case .battery(let fraction, let text):
            HStack(spacing: 6) {
                BatteryGlyph(fraction: fraction)
                Text(text).font(.system(size: 12).monospacedDigit())
            }
            .foregroundStyle(LauncherTheme.text2)
        case .badge(let title, let emphasized):
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(emphasized ? LauncherTheme.clay : LauncherTheme.chip))
                .foregroundStyle(emphasized ? LauncherTheme.onClay : LauncherTheme.text)
        case .pill(let title, let prominent):
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(Capsule().fill(prominent ? LauncherTheme.accent : LauncherTheme.chip))
                .foregroundStyle(prominent ? LauncherTheme.onAccent : LauncherTheme.text)
        }
    }
}

private struct VolumeSlider: View {
    let spec: SearchSlider
    let onChange: () -> Void
    @State private var dragValue: Double?

    private let width: CGFloat = 200

    var body: some View {
        let value = dragValue ?? spec.value
        ZStack(alignment: .leading) {
            Capsule().fill(LauncherTheme.hairline).frame(height: 4)
            Capsule().fill(LauncherTheme.accent).frame(width: width * value, height: 4)
            Circle()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                .frame(width: 16, height: 16)
                .offset(x: width * value - 8)
        }
        .frame(width: width, height: 20)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            let v = min(max(drag.location.x / width, 0), 1)
            dragValue = v
            spec.change(v)
            onChange()
        }.onEnded { _ in dragValue = nil })
    }
}

private struct BatteryGlyph: View {
    let fraction: Double?

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3).stroke(LauncherTheme.text2, lineWidth: 1).frame(width: 21, height: 11)
            RoundedRectangle(cornerRadius: 1.5).fill(LauncherTheme.text)
                .frame(width: 17 * (fraction ?? 0), height: 7).padding(.leading, 2)
            RoundedRectangle(cornerRadius: 1).fill(LauncherTheme.text2).frame(width: 2, height: 4).offset(x: 22)
        }
        .frame(width: 24, height: 12, alignment: .leading)
    }
}

/// A small keycap: "esc", "↵ Open", or a key in the footer.
private struct KeyChip: View {
    let text: String
    var subtle = false
    var wide = false

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(subtle ? LauncherTheme.text2 : LauncherTheme.text)
            .padding(.horizontal, wide ? 8 : (subtle ? 7 : 4))
            .frame(minWidth: wide ? 0 : 18, minHeight: wide || subtle ? 20 : 18)
            .background(RoundedRectangle(cornerRadius: wide || subtle ? 6 : 5, style: .continuous).fill(LauncherTheme.chip))
    }
}

private struct ResultIcon: View {
    let icon: SearchIcon

    var body: some View {
        switch icon {
        case .symbol(let name):
            // Same tile the design uses for commands: a chip with a monochrome glyph.
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LauncherTheme.chip)
                .overlay(Image(systemName: name)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(LauncherTheme.text))
        case .file(let path):
            Image(nsImage: IconCache.icon(forFile: path))
                .resizable()
        case .claude:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LauncherTheme.clay.opacity(0.16))
                .overlay(ClaudeSpark().fill(LauncherTheme.clay).frame(width: 16, height: 16))
        }
    }
}

/// Finder icons, loaded lazily and cached in memory by path.
@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(forFile path: String) -> NSImage {
        if let hit = cache[path] { return hit }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache[path] = image
        return image
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover   // follows light and dark, unlike .hudWindow which is always dark
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
