import AppKit

/// Draws the snapshot while the real window retains its responder and frame.
@MainActor
final class WindowRevealView: NSView {
    static let duration: TimeInterval = 0.18
    private let image: NSImage
    var elapsed: TimeInterval = 0 { didSet { needsDisplay = true } }

    init(frame: NSRect, image: NSImage) {
        self.image = image
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func appearance(at elapsed: TimeInterval) -> (offset: CGFloat, opacity: CGFloat) {
        let time = min(1, max(0, elapsed / duration))
        let progress = 1 - pow(1 - time, 3)
        return (4 * (1 - progress), 0.5 + 0.5 * progress)
    }

    override func draw(_ dirtyRect: NSRect) {
        let state = Self.appearance(at: elapsed)
        image.draw(in: bounds.offsetBy(dx: 0, dy: state.offset), from: .zero,
                   operation: .sourceOver, fraction: state.opacity)
    }
}
