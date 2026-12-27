import AppKit
import KajoMusic
import SwiftUI

/// Bars that move while music plays and settle into dots when it pauses. They
/// do not follow the sound, which Kajo cannot hear.
///
/// Core Animation moves them outside the app. Redrawing them from SwiftUI many
/// times a second laid out the whole island each time.
struct WaveformView: NSViewRepresentable {
    let isPlaying: Bool
    let isMoving: Bool
    /// Grey without one.
    let tint: ArtworkTint?
    let height: CGFloat
    /// The screen is composited again for every frame, so the cost grows with this.
    let framesPerSecond: Float

    func makeNSView(context: Context) -> WaveformBarsView { WaveformBarsView(height: height, framesPerSecond: framesPerSecond) }

    func updateNSView(_ view: WaveformBarsView, context: Context) {
        view.color(tint)
        view.show(isPlaying ? (isMoving ? .moving : .still) : .dots)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WaveformBarsView, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }
}

final class WaveformBarsView: NSView {
    enum Pose { case dots, still, moving }

    private static let resting: [CGFloat] = [0.5, 0.65, 1, 0.65, 0.65, 0.35]

    private static let grey = NSColor.white.withAlphaComponent(0.55).cgColor

    private let height: CGFloat
    private let framesPerSecond: Float
    private let bars = WaveformBarsView.resting.map { _ in CALayer() }
    private var pose: Pose?
    private var tint: ArtworkTint?

    private var barWidth: CGFloat { height * 0.15 }
    private var spacing: CGFloat { height * 0.11 }

    init(height: CGFloat, framesPerSecond: Float) {
        self.height = height
        self.framesPerSecond = framesPerSecond
        super.init(frame: .zero)
        wantsLayer = true
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = Self.grey
            bar.cornerRadius = barWidth / 2
            bar.position = CGPoint(x: barWidth / 2 + CGFloat(index) * (barWidth + spacing), y: height / 2)
            layer?.addSublayer(bar)
        }
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(bars.count) * (barWidth + spacing) - spacing, height: height)
    }

    func color(_ next: ArtworkTint?) {
        guard next != tint else { return }
        tint = next
        let color = next.map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1).cgColor } ?? Self.grey
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars {
            let change = CABasicAnimation(keyPath: "backgroundColor")
            change.fromValue = bar.presentation()?.backgroundColor ?? bar.backgroundColor
            change.duration = 0.35
            bar.backgroundColor = color
            bar.add(change, forKey: "color")
        }
        CATransaction.commit()
    }

    func show(_ next: Pose) {
        guard next != pose else { return }
        let isFirst = pose == nil
        pose = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            let shown = bar.presentation()?.bounds.height ?? bar.bounds.height
            let settled = next == .dots ? barWidth : height * Self.resting[index]
            bar.removeAnimation(forKey: "settle")
            bar.removeAnimation(forKey: "dance")
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: settled)
            let settling = isFirst ? 0 : 0.25
            if !isFirst {
                let settle = CABasicAnimation(keyPath: "bounds.size.height")
                settle.fromValue = shown
                settle.duration = settling
                settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bar.add(settle, forKey: "settle")
            }
            if next == .moving { bar.add(dance(index, after: settling, on: bar), forKey: "dance") }
        }
        CATransaction.commit()
    }

    /// Every bar loops at its own length, so no pattern is seen to repeat.
    private func dance(_ index: Int, after delay: TimeInterval, on bar: CALayer) -> CAAnimation {
        let steps = 9, resting = Self.resting[index]
        let levels = (0...steps).map { step -> CGFloat in
            guard step > 0, step < steps else { return resting }
            return 0.25 + 0.75 * abs(sin(Double(step) * 2.4 + Double(index) * 1.9))
        }
        let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
        animation.values = levels.map { max(barWidth, height * $0) }
        animation.calculationMode = .cubic
        animation.duration = 1.9 + 0.23 * Double(index)
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = CAFrameRateRange(
            minimum: framesPerSecond * 0.8, maximum: framesPerSecond * 1.25, preferred: framesPerSecond)
        animation.beginTime = bar.convertTime(CACurrentMediaTime(), from: nil) + delay
        return animation
    }
}
