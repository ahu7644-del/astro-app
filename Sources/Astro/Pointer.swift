import AppKit
import AstroCore
import SwiftUI

/// Astro's own mouse pointer. It shows where Astro works, while the user's pointer stays theirs.
/// It is only a picture: clicks pass through it, and an action never waits for its trail or ripple.
@MainActor
final class Pointer: NSObject {
    enum Style { case move, typing, scrolling, waiting, blocked }

    private typealias P = Look.Pointer

    private var window: NSPanel?
    private let stage = NSView()
    private let label = NSHostingView(rootView: PointerLabel(text: ""))
    private let arrow = CALayer(), mark = CALayer()
    /// The trail fades out toward its thin end.
    private let trail = CAGradientLayer(), shape = CALayer()
    /// The small pointer next to the user's own. It makes way while this one works.
    static weak var companion: Companion?
    /// From the widest and faintest to the full color, so the trail has soft sides.
    private let glow = P.glow.map { _ in CAShapeLayer() }

    private var glide: Glide?
    private var began = 0.0
    private var place = CGPoint.zero
    /// Where the arrow really was, with the times.
    private var path: [(at: Double, point: CGPoint)] = []
    private var link: CADisplayLink?
    private var rest: Task<Void, Never>?
    private var style = Style.move
    private var target: CGRect?

    /// For measurements: called for each frame that is drawn.
    var onFrame: ((CADisplayLink) -> Void)?
    var isDrawing: Bool { link != nil }

    // MARK: - What Astro says to it

    /// Glides to a point on the screen, counted from the top left as macOS events are, and returns
    /// at the moment it arrives. `around` is the control there, which the label stays clear of.
    func go(to p: CGPoint, label text: String, style: Style = .move, around: CGRect? = nil) async {
        let now = CACurrentMediaTime(), shown = window?.isVisible == true
        let end = flip(p)
        appear()
        if !shown { place = clamp(Self.companion?.tip ?? NSEvent.mouseLocation) }
        let speed = glide.map { $0.velocity(at: now - began) } ?? .zero
        if let glide { place = glide.position(at: now - began) }
        // What was drawn ahead for the old way did not happen.
        path.removeAll { $0.at > now }
        let g = Glide(from: place, to: end, speed: speed, feel: Look.calm ? P.calmFeel : P.feel)
        glide = g
        began = now
        target = around.map { CGRect(x: $0.minX, y: flip(CGPoint(x: 0, y: $0.maxY)).y, width: $0.width, height: $0.height) }
        wear(style)
        write(text, after: g.duration + P.labelDelay)
        run()
        restLater()
        try? await Task.sleep(until: .now + .seconds(max(0, began + g.duration - CACurrentMediaTime())), tolerance: .zero, clock: .continuous)
    }

    /// Called in the moment of the real click.
    func press() {
        guard window?.isVisible == true else { return }
        let ring = CAShapeLayer(), r = P.rippleSize / 2, at = glide?.to ?? place
        ring.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: P.rippleSize, height: P.rippleSize), transform: nil)
        ring.position = at
        ring.fillColor = P.violet.withAlphaComponent(0.14).cgColor
        ring.strokeColor = P.violet.cgColor
        ring.lineWidth = 2
        ring.opacity = 0
        stage.layer?.insertSublayer(ring, below: arrow)
        let time = Look.calm ? 0.12 : P.ripple
        animate(ring, "transform.scale", [0.15, 1], time, .easeOut)
        animate(ring, "opacity", [0.95, 0.7, 0], time, .easeOut)
        remove(ring, after: time)
        if !Look.calm {
            animate(arrow, "transform.scale.y", [1, 0.78, 1.06, 1], P.squash, .easeOut)
            animate(arrow, "transform.scale.x", [1, 1.12, 0.97, 1], P.squash, .easeOut)
        }
        restLater()
    }

    /// Says what Astro does where the pointer already is.
    func say(_ text: String, style: Style = .move) {
        guard window?.isVisible == true else { return }
        wear(style)
        write(text, after: 0)
        if style == .blocked, !Look.calm { animate(arrow, "transform.translation.x", [0, -6, 5, -3, 0], 0.28, .easeOut) }
        restLater()
    }

    func hide() {
        rest?.cancel()
        guard let window, window.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.2
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let w = self.window, w.alphaValue < 0.05 else { return }
                self.stop()
                self.glide = nil
                w.orderOut(nil)
                Self.companion?.isAway = false
            }
        })
    }

    private func restLater() {
        rest?.cancel()
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(P.rest))
            if !Task.isCancelled { self?.hide() }
        }
    }

    // MARK: - The stage

    /// macOS events count from the top of the main screen, windows from its bottom.
    private func flip(_ p: CGPoint) -> CGPoint {
        let top = NSScreen.screens.first?.frame.maxY ?? 0, origin = window?.frame.origin ?? area.origin
        return CGPoint(x: p.x - origin.x, y: top - p.y - origin.y)
    }
    private func clamp(_ p: CGPoint) -> CGPoint { let o = window?.frame.origin ?? .zero; return CGPoint(x: p.x - o.x, y: p.y - o.y) }
    private var area: CGRect { NSScreen.screens.reduce(.null) { $0.union($1.frame) } }

    private func appear() {
        let w = window ?? build()
        if w.frame != area {
            w.setFrame(area, display: false)
            stage.frame = CGRect(origin: .zero, size: area.size)
        }
        w.alphaValue = 1
        if !w.isVisible { w.orderFrontRegardless() }
        Self.companion?.isAway = true
    }

    private func build() -> NSPanel {
        let w = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.level = .screenSaver
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        // Clicks go through it, always.
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        stage.frame = CGRect(origin: .zero, size: area.size)
        stage.wantsLayer = true
        stage.setAccessibilityElement(false)
        w.contentView = stage
        window = w

        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        for (l, g) in zip(glow, P.glow) {
            l.fillColor = CGColor(gray: 0, alpha: g.strength)
            shape.addSublayer(l)
        }
        trail.colors = [P.violet.withAlphaComponent(0).cgColor, P.violet.cgColor]
        trail.mask = shape
        arrow.contents = Self.drawArrow(scale: scale)
        arrow.contentsScale = scale
        arrow.bounds = CGRect(origin: .zero, size: Self.canvas)
        // The arrow turns and squashes around its tip.
        arrow.anchorPoint = CGPoint(x: Self.tip.x / Self.canvas.width, y: 1 - Self.tip.y / Self.canvas.height)
        mark.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        mark.contentsGravity = .resizeAspect
        mark.contentsScale = scale
        mark.position = CGPoint(x: Self.tip.x + 25, y: Self.canvas.height - Self.tip.y - 3)
        arrow.addSublayer(mark)
        for l in [trail, arrow] { stage.layer?.addSublayer(l) }
        label.setAccessibilityElement(false)
        label.alphaValue = 0
        stage.addSubview(label)
        return w
    }

    // MARK: - Moving

    private func run() {
        guard link == nil else { return }
        let l = stage.displayLink(target: self, selector: #selector(frame))
        let most = Float(NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60)
        l.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, most), maximum: most, preferred: most)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stop() {
        link?.invalidate()
        link = nil
        path = []
        still { for l in glow { l.path = nil } }
    }

    @objc private func frame(_ l: CADisplayLink) {
        guard let glide else { return stop() }
        // The picture shows at the next refresh, so it is drawn for then.
        let now = max(l.targetTimestamp, CACurrentMediaTime()), time = now - began
        // Between two frames the path is a curve, too.
        let last = max(path.last?.at ?? began, now - P.trail)
        for i in 1...12 {
            let t = last + (now - last) * Double(i) / 12
            if t >= began, t - began <= glide.duration + 0.02 { path.append((t, glide.position(at: t - began))) }
        }
        path.removeAll { now - $0.at > P.trail }
        place = glide.position(at: time)
        let v = glide.velocity(at: time)
        still {
            arrow.position = place
            let lean = Look.calm ? 0 : -max(-1, min(1, v.dx / P.leanSpeed)) * P.lean
            arrow.setAffineTransform(CGAffineTransform(rotationAngle: lean))
            drawTrail(now)
        }
        onFrame?(l)
        // Nothing moves any more, so nothing is drawn any more.
        if time > glide.duration + P.trail { stop() }
    }

    private func drawTrail(_ now: Double) {
        guard !Look.calm, path.count > 2, let old = path.first?.point, let new = path.last?.point, hypot(new.x - old.x, new.y - old.y) > 6 else {
            for l in glow { l.path = nil }
            return
        }
        // The trail leaves from the middle of the arrow, not from its tip.
        let points = path.map { CGPoint(x: $0.point.x + P.size.width * 0.36, y: $0.point.y - P.size.height * 0.42) }
        let tail = points[0], head = points[points.count - 1]
        let box = points.dropFirst().reduce(CGRect(origin: points[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }.insetBy(dx: -30, dy: -30)
        /// A shape around the path, thin at its tail.
        func ribbon(_ width: Double) -> CGPath {
            var left: [CGPoint] = [], right: [CGPoint] = []
            for (i, p) in points.enumerated() {
                let a = points[max(i - 1, 0)], b = points[min(i + 1, points.count - 1)], d = max(hypot(b.x - a.x, b.y - a.y), 0.001)
                let young = 1 - (now - path[i].at) / P.trail, round = min(1, hypot(head.x - p.x, head.y - p.y) / (width * 0.5 + 1))
                // Thin at the tail, and round where the arrow sits on it.
                let half = width / 2 * pow(max(young, 0), 1.4) * (1 - (1 - round) * (1 - round)).squareRoot()
                let n = CGVector(dx: -(b.y - a.y) / d * half, dy: (b.x - a.x) / d * half)
                left.append(CGPoint(x: p.x + n.dx - box.minX, y: p.y + n.dy - box.minY))
                right.append(CGPoint(x: p.x - n.dx - box.minX, y: p.y - n.dy - box.minY))
            }
            let path = CGMutablePath()
            path.addLines(between: left + right.reversed())
            path.closeSubpath()
            return path
        }
        trail.frame = box
        shape.frame = CGRect(origin: .zero, size: box.size)
        for (l, g) in zip(glow, P.glow) {
            l.frame = shape.bounds
            l.path = ribbon(P.trailWidth * g.width)
        }
        trail.startPoint = CGPoint(x: (tail.x - box.minX) / box.width, y: (tail.y - box.minY) / box.height)
        trail.endPoint = CGPoint(x: (head.x - box.minX) / box.width, y: (head.y - box.minY) / box.height)
    }

    // MARK: - Looks

    private func wear(_ new: Style) {
        style = new
        let look: (String, NSColor)? = switch new {
        case .move: nil
        case .typing: ("character.cursor.ibeam", P.violet)
        case .scrolling: ("arrow.up.and.down", P.violet)
        case .waiting: ("hourglass", .systemGray)
        case .blocked: ("nosign", .systemOrange)
        }
        still {
            mark.contents = look.flatMap { Self.drawMark($0.0, $0.1) }
            arrow.opacity = new == .waiting ? 0.75 : 1
        }
    }

    private func write(_ text: String, after delay: Double) {
        label.layer?.removeAllAnimations()
        label.alphaValue = 0
        guard !text.isEmpty else { return }
        label.rootView = PointerLabel(text: text)
        let size = label.fittingSize, tip = glide?.to ?? place
        label.frame = CGRect(origin: Label.place(size: size, tip: tip, target: target, inside: visible(around: tip)), size: size)
        let shown = text
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.label.rootView.text == shown else { return }
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.1
                self.label.animator().alphaValue = 1
            }
        }
    }

    private func visible(around p: CGPoint) -> CGRect {
        let o = window?.frame.origin ?? .zero, there = CGPoint(x: p.x + o.x, y: p.y + o.y)
        let screen = NSScreen.screens.first { $0.frame.contains(there) } ?? NSScreen.main
        return (screen?.visibleFrame ?? area).offsetBy(dx: -o.x, dy: -o.y).insetBy(dx: 8, dy: 8)
    }

    // MARK: - Drawing

    static let canvas = CGSize(width: 60, height: 60)
    /// The arrow's tip in its picture, from the top left.
    static let tip = CGPoint(x: 16, y: 14)

    static func drawArrow(scale: Double) -> CGImage? {
        let r = CGRect(x: tip.x, y: canvas.height - tip.y - P.size.height, width: P.size.width, height: P.size.height)
        let path = CGMutablePath()
        // A dart with soft corners. Its tip points up and left.
        let corners = [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0.40), CGPoint(x: 0.45, y: 0.33), CGPoint(x: 0.18, y: 0)]
            .map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) }
        path.move(to: CGPoint(x: (corners[0].x + corners[3].x) / 2, y: (corners[0].y + corners[3].y) / 2))
        for (i, radius) in [(0, 1.6), (1, 2.6), (2, 3), (3, 2.6)] { path.addArc(tangent1End: corners[i], tangent2End: corners[(i + 1) % 4], radius: radius) }
        path.closeSubpath()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: Int(canvas.width * scale), height: Int(canvas.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let fill = CGGradient(colorsSpace: space, colors: [P.violet.cgColor, P.deep.cgColor] as CFArray, locations: [0, 1]) else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.setLineJoin(.round)
        // A soft shadow under a white edge, like the pointer of macOS.
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -1.5 * scale), blur: 3.5 * scale, color: CGColor(gray: 0, alpha: 0.38))
        c.setStrokeColor(.white)
        c.setLineWidth(4)
        c.addPath(path)
        c.strokePath()
        c.restoreGState()
        c.setStrokeColor(.white)
        c.setLineWidth(4)
        c.addPath(path)
        c.strokePath()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(fill, start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.midX + 4, y: r.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        return c.makeImage()
    }

    private static func drawMark(_ symbol: String, _ color: NSColor) -> NSImage? {
        guard let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .bold).applying(.init(paletteColors: [.white]))) else { return nil }
        return NSImage(size: NSSize(width: 22, height: 22), flipped: false) { r in
            NSColor.white.setFill()
            NSBezierPath(ovalIn: r).fill()
            color.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 1.5, dy: 1.5)).fill()
            let s = icon.size, k = min(1, 13 / max(s.width, s.height))
            icon.draw(in: CGRect(x: r.midX - s.width * k / 2, y: r.midY - s.height * k / 2, width: s.width * k, height: s.height * k))
            return true
        }
    }

    /// Changes without the animation that layers add by themselves.
    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// These run on their own, outside of Astro's code, so no action waits for them.
    private func animate(_ l: CALayer, _ key: String, _ values: [Double], _ time: Double, _ curve: CAMediaTimingFunctionName) {
        let a = CAKeyframeAnimation(keyPath: key)
        a.values = values
        a.duration = time
        a.timingFunction = CAMediaTimingFunction(name: curve)
        l.add(a, forKey: key)
    }

    private func remove(_ l: CALayer, after time: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time + 0.05) { l.removeFromSuperlayer() }
    }
}

private struct PointerLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: 260)
            .fixedSize(horizontal: true, vertical: true)
            .astroGlass(Capsule())
            .accessibilityHidden(true)
    }
}
