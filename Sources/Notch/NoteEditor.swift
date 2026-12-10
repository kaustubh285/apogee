import AppKit
import SwiftUI

/// Plain-text editor backed by a real NSTextView.
///
/// Unlike SwiftUI's TextEditor, the text view always fills the whole visible area, so a
/// click anywhere in the box (including below the last line) places the caret, as in Notes.
struct NoteEditor: NSViewRepresentable {
    @Binding var text: String
    /// True when an explicit focus request (tab click, hotkey) hasn't been handled yet.
    var shouldFocus: Bool
    var didFocus: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FillingScrollView {
        let textView = NSTextView(frame: .zero)
        textView.delegate = context.coordinator
        textView.string = text

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = .systemFont(ofSize: 13)
        textView.textColor = .white
        textView.insertionPointColor = .white
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.focusRingType = .none

        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        let scrollView = FillingScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: FillingScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text { textView.string = text }

        if shouldFocus {
            didFocus()
            DispatchQueue.main.async {
                guard let window = textView.window else { return }
                window.makeKey()
                window.makeFirstResponder(textView)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteEditor

        init(_ parent: NoteEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}

/// Keeps the text view at least as tall as the visible area, so empty space is clickable.
final class FillingScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let textView = documentView as? NSTextView else { return }
        let height = contentSize.height
        if textView.minSize.height != height {
            textView.minSize = NSSize(width: 0, height: height)
            textView.frame.size.height = max(textView.frame.height, height)
        }
    }
}
