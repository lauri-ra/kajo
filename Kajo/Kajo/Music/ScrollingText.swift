import AppKit
import SwiftUI

/// One line that scrolls past when it does not fit, resting at the start each time.
///
/// Core Animation moves it outside the app, so the island is not laid out for it.
struct ScrollingText: NSViewRepresentable {
    let text: String
    let weight: NSFont.Weight
    let color: FaintWhite
    let isMoving: Bool

    func makeNSView(context: Context) -> ScrollingTextView { ScrollingTextView() }

    func updateNSView(_ view: ScrollingTextView, context: Context) {
        let opacity = color.value(isIncreased: context.environment.increasesContrast)
        view.show(NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: NSColor.white.withAlphaComponent(opacity),
        ]), isMoving: isMoving)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ScrollingTextView, context: Context) -> CGSize? {
        let full = nsView.textSize
        return CGSize(width: min(proposal.width ?? full.width, full.width), height: full.height)
    }
}

final class ScrollingTextView: NSView {
    private static let gap: CGFloat = 36
    private static let pointsPerSecond: CGFloat = 28
    private static let rest: TimeInterval = 2.5
    private static let fade: CGFloat = 12

    private let line = CALayer()
    /// The second follows the first, so the start comes round again without a jump.
    private let copies = [CATextLayer(), CATextLayer()]
    private let edges = CAGradientLayer()
    private var text = NSAttributedString()
    private var isMoving = false
    private var laidOutWidth: CGFloat?

    private(set) var textSize = CGSize.zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        line.anchorPoint = .zero
        for copy in copies {
            copy.anchorPoint = .zero
            line.addSublayer(copy)
        }
        layer?.addSublayer(line)
        edges.startPoint = CGPoint(x: 0, y: 0.5)
        edges.endPoint = CGPoint(x: 1, y: 0.5)
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The button around it takes the clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ text: NSAttributedString, isMoving: Bool) {
        let isNewText = text != self.text
        guard isNewText || isMoving != self.isMoving else { return }
        self.text = text
        self.isMoving = isMoving
        if isNewText {
            let size = text.size()
            textSize = CGSize(width: ceil(size.width), height: ceil(size.height))
            invalidateIntrinsicContentSize()
        }
        arrange(keepsPlace: !isNewText && !isMoving)
    }

    override func layout() {
        super.layout()
        if laidOutWidth != bounds.width { arrange(keepsPlace: false) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        copies.forEach { $0.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    /// - Parameter keepsPlace: Stops where it is, since jumping back to the start
    ///   would show while the island closes.
    private func arrange(keepsPlace: Bool) {
        laidOutWidth = bounds.width
        guard bounds.width > 0 else { return }
        let overflows = textSize.width > bounds.width + 0.5
        let place = keepsPlace ? line.presentation()?.position.x ?? 0 : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        line.removeAllAnimations()
        edges.removeAllAnimations()
        line.position = CGPoint(x: place, y: 0)
        for (index, copy) in copies.enumerated() {
            copy.string = text
            copy.isHidden = index > 0 && !overflows
            copy.frame = CGRect(x: CGFloat(index) * (textSize.width + Self.gap), y: 0,
                                width: textSize.width, height: bounds.height)
        }
        let solid = NSColor.black.cgColor, clear = NSColor.clear.cgColor
        let resting = [solid, solid, solid, clear], passing = [clear, solid, solid, clear]
        let edge = NSNumber(value: Self.fade / bounds.width)
        edges.frame = bounds
        edges.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
        edges.colors = place < 0 ? passing : resting
        layer?.mask = overflows ? edges : nil
        guard overflows, isMoving else { return }

        let distance = textSize.width + Self.gap
        let duration = Self.rest + distance / Self.pointsPerSecond
        let start = Self.rest / duration
        let scroll = CAKeyframeAnimation(keyPath: "position.x")
        scroll.values = [0, 0, -distance]
        scroll.keyTimes = [0, NSNumber(value: start), 1]
        // The first letters must not be faded while they rest at the edge.
        let fading = CAKeyframeAnimation(keyPath: "colors")
        fading.values = [resting, resting, passing, passing, resting]
        fading.keyTimes = [0, start, start + 0.3 / duration, 1 - 0.3 / duration, 1].map { NSNumber(value: $0) }
        for (animation, layer) in [(scroll, line as CALayer), (fading, edges)] {
            animation.duration = duration
            animation.repeatCount = .infinity
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            layer.add(animation, forKey: "scroll")
        }
    }
}
