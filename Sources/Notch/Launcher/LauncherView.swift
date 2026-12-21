import AppKit
import NotchCore
import SwiftUI

/// Drives the fade and scale on open. Closing is instant (the panel just hides).
@MainActor
final class LauncherPresentation: ObservableObject {
    @Published var isShown = false
    /// Bumped on every open so the field grabs the caret again.
    @Published var focusTick = 0
}

enum LauncherMetrics {
    static let width: CGFloat = 680
    static let fieldHeight: CGFloat = 56
    static let rowHeight: CGFloat = 44
    static let corner: CGFloat = 16

    static func height(rows: Int) -> CGFloat {
        fieldHeight + (rows > 0 ? CGFloat(rows) * rowHeight + 8 : 0)
    }
}

struct LauncherView: View {
    @ObservedObject var model: SearchViewModel
    @ObservedObject var presentation: LauncherPresentation
    @FocusState private var fieldFocused: Bool

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.secondary)
                TextField("Search apps, calculate, convert", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22))
                    .focused($fieldFocused)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 18)
            .frame(height: LauncherMetrics.fieldHeight)

            if !model.results.isEmpty {
                Divider().opacity(0.5)
                VStack(spacing: 0) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                        ResultRow(result: result, selected: index == model.selection)
                            .onHover { if $0 { model.select(index) } }
                            .onTapGesture { model.select(index); model.runPrimary() }
                    }
                }
                .padding(.vertical, 4)
            }
            Spacer(minLength: 0)
        }
        .frame(width: LauncherMetrics.width, height: LauncherMetrics.height(rows: model.results.count), alignment: .top)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: LauncherMetrics.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LauncherMetrics.corner, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .opacity(presentation.isShown ? 1 : 0)
        .scaleEffect(presentation.isShown || reduceMotion ? 1 : 0.97)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: presentation.isShown)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: presentation.focusTick) { _, _ in fieldFocused = true }
        .onAppear { fieldFocused = true }
    }
}

private struct ResultRow: View {
    let result: SearchResult
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            ResultIcon(icon: result.icon)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.title).font(.system(size: 15)).lineLimit(1)
                if let subtitle = result.subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if selected {
                Text(result.primary.hint).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: LauncherMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color.primary.opacity(0.10) : .clear)
                .padding(.horizontal, 6)
        )
        .contentShape(Rectangle())
    }
}

private struct ResultIcon: View {
    let icon: SearchIcon

    var body: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
        case .file(let path):
            Image(nsImage: IconCache.icon(forFile: path))
                .resizable()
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
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
