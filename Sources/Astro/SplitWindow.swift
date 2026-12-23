import AppKit
import AstroCore

/// Draws a bubble while it splits off, across the space between the two. Clicks go through it.
/// The whole movement is handed to macOS at once, so nothing Astro does meanwhile can make it stutter.
@MainActor
final class SplitWindow: NSPanel {
    private var course: CellSplit.Course
    private let drawing: SplitDrawing
    private let area: CGRect, top: Double
    private var began = 0.0, seconds = 0.0

    init(_ split: CellSplit, top: Double, color: CGColor, start: CGColor? = nil) {
        (course, self.top) = (.init(split), top)
        // With room for a bubble that gets bigger on the way.
        let d = split.daughter
        area = split.area.union(CGRect(x: d.midX - Placement.width / 2, y: d.minY, width: Placement.width, height: Placement.tallest).insetBy(dx: -40, dy: -40)).integral
        drawing = SplitDrawing(area: area, color: color, start: start)
        super.init(contentRect: NSRect(x: area.minX, y: top - area.maxY, width: area.width, height: area.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let stage = NSView(frame: NSRect(origin: .zero, size: area.size))
        stage.wantsLayer = true
        stage.setAccessibilityElement(false)
        stage.layer?.addSublayer(drawing)
        // It is only seen outside of what it comes out of: not through the glass of the bar, and not over the words of a bubble.
        let m = split.mother.insetBy(dx: 0.5, dy: 0.5), round = split.fromBar ? m.height / 2 : min(CellSplit.radius, m.height / 2)
        let outside = CGMutablePath()
        outside.addRect(CGRect(origin: .zero, size: area.size))
        outside.addRoundedRect(in: CGRect(x: m.minX - area.minX, y: area.maxY - m.maxY, width: m.width, height: m.height), cornerWidth: round, cornerHeight: round)
        let mask = CAShapeLayer()
        mask.path = outside
        mask.fillRule = .evenOdd
        stage.layer?.mask = mask
        contentView = stage
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func play(_ seconds: Double) {
        (began, self.seconds) = (CACurrentMediaTime(), seconds)
        drawing.play(course, seconds)
    }

    /// The bubble will be somewhere else. False if that is outside of this window.
    func turn(to frame: NSRect) -> Bool {
        let place = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height), now = (CACurrentMediaTime() - began) / seconds
        guard area.contains(place.insetBy(dx: -30, dy: -30)), now < 1 else { return false }
        course.turn(to: place, at: now)
        drawing.play(course, seconds, from: now)
        return true
    }

    /// The real bubble is in its place, so this one goes.
    func fade() {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.16
            animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { self.orderOut(nil) } })
    }
}

/// The dividing cell: a card and the two halves of its neck, all in one color.
final class SplitDrawing: CALayer {
    private let cell = CALayer(), nub = CAShapeLayer(), tail = CAShapeLayer()
    private let area: CGRect
    /// The color it begins with, when what it comes out of has another one.
    private let start: CGColor?

    init(area: CGRect, color: CGColor, start: CGColor? = nil) {
        (self.area, self.start) = (area, start)
        super.init()
        frame = CGRect(origin: .zero, size: area.size)
        cell.backgroundColor = color
        cell.cornerCurve = .continuous
        cell.shadowOpacity = 0.2
        cell.shadowRadius = 12
        cell.shadowOffset = CGSize(width: 0, height: -5)
        for l in [nub, tail] { l.fillColor = color }
        // This half of the neck stays with the bar.
        if let start { nub.fillColor = start }
        for l in [cell, nub, tail] { addSublayer(l) }
    }
    override init(layer: Any) {
        area = (layer as? SplitDrawing)?.area ?? .zero
        start = (layer as? SplitDrawing)?.start
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { nil }

    /// Shapes count from the top, layers from the bottom.
    private func place(_ r: CGRect) -> CGRect { CGRect(x: r.minX - area.minX, y: area.maxY - r.maxY, width: r.width, height: r.height) }
    private func place(_ p: CGPath) -> CGPath {
        var t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -area.minX, ty: area.maxY)
        return p.copy(using: &t) ?? p
    }
    private func shadow(_ s: CellSplit.Shape) -> CGPath {
        let r = min(s.radius, s.cell.width / 2, s.cell.height / 2)
        return CGPath(roundedRect: CGRect(origin: .zero, size: s.cell.size), cornerWidth: r, cornerHeight: r, transform: nil)
    }

    /// One moment, without moving.
    func show(_ s: CellSplit.Shape) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cell.frame = place(s.cell)
        cell.cornerRadius = s.radius
        cell.shadowPath = shadow(s)
        nub.path = place(s.nub.path)
        tail.path = place(s.tail.path)
        CATransaction.commit()
    }

    /// `from` is the moment it begins with, if it is on its way already.
    func play(_ course: CellSplit.Course, _ seconds: Double, from: Double = 0) {
        let moments = (0...90).map { course.at(from + (1 - from) * Double($0) / 90) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        show(moments[90])
        func move(_ l: CALayer, _ key: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values
            a.duration = seconds * (1 - from)
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(a, forKey: key)
        }
        let frames = moments.map { place($0.cell) }
        move(cell, "bounds", frames.map { NSValue(rect: NSRect(origin: .zero, size: $0.size)) })
        move(cell, "position", frames.map { NSValue(point: NSPoint(x: $0.midX, y: $0.midY)) })
        move(cell, "cornerRadius", moments.map(\.radius))
        move(cell, "shadowPath", moments.map(shadow))
        move(nub, "path", moments.map { place($0.nub.path) })
        move(tail, "path", moments.map { place($0.tail.path) })
        if let start, from == 0 {
            for (l, key) in [(cell, "backgroundColor"), (tail, "fillColor")] {
                let a = CABasicAnimation(keyPath: key)
                (a.fromValue, a.duration, a.timingFunction) = (start, seconds * 0.8, CAMediaTimingFunction(name: .easeIn))
                l.add(a, forKey: key)
            }
        }
        CATransaction.commit()
        // Now, and not when Astro has finished what it is doing.
        CATransaction.flush()
    }
}
