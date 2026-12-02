import AppKit
import SwiftUI

/// Transparent hit-testing layer over the picture. A two-finger horizontal
/// scroll scrubs, a vertical scroll changes volume, and a double-click toggles
/// full screen. Keyboard commands live in GenAApp.
struct PlaybackInputSurface: NSViewRepresentable {
    var onScroll: (CGFloat, CGFloat) -> Void
    var onDoubleClick: () -> Void

    func makeNSView(context: Context) -> InputView {
        let view = InputView()
        view.onScroll = onScroll
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: InputView, context: Context) {
        nsView.onScroll = onScroll
        nsView.onDoubleClick = onDoubleClick
    }
}

final class InputView: NSView {
    var onScroll: ((CGFloat, CGFloat) -> Void)?
    var onDoubleClick: (() -> Void)?

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if event.clickCount >= 2 {
            onDoubleClick?()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event.scrollingDeltaX, event.scrollingDeltaY)
    }
}
