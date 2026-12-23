import AppKit
import AstroCore

/// The ring and the arrow of one note. Every click goes through them, and they never take the focus.
/// Pictures for the AI only show the app in front, so they are never in one.
@MainActor
final class DrawingWindow {
    struct Lines: Equatable {
        var ring: Drawing.Stroke?
        var arrow: Drawing.Arrow?
        let thing: CGRect
        let f: Double
    }
    private static let red = NSColor.systemRed.cgColor
    private let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let ring = CAShapeLayer(), pen = CAShapeLayer(), line = CAShapeLayer(), head = CAShapeLayer()
    private var look: Lines?, area = CGRect.zero
    var thing: CGRect? { look?.thing }

    init() {
        window.level = .statusBar
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NSView()
        v.wantsLayer = true
        v.setAccessibilityElement(false)
        window.contentView = v
        ring.fillColor = Self.red
        ring.mask = pen
        for l in [pen, line, head] { (l.fillColor, l.strokeColor, l.lineCap, l.lineJoin) = (nil, Self.red, .round, .round) }
        for l in [ring, line, head] {
            // A soft edge, so it can be seen on any color.
            (l.shadowOpacity, l.shadowRadius, l.shadowOffset) = (0.35, 1.5, .zero)
            v.layer?.addSublayer(l)
        }
    }

    /// `top` is the upper edge of the main display, from where the drawing counts.
    func show(_ new: Lines, top: Double) {
        guard new != look else { return }
        let isNew = look == nil
        look = new
        let points = (new.ring?.points ?? []) + (new.arrow.map { $0.line + $0.head } ?? [])
        area = points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }.insetBy(dx: -1.5 * new.f, dy: -1.5 * new.f)
        window.setFrame(NSRect(x: area.minX, y: top - area.maxY, width: area.width, height: area.height), display: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.path = path(new.ring?.outline ?? [], closed: true)
        pen.path = path(new.ring?.points ?? [])
        // Just wide enough, or the ring's end would show next to its beginning.
        pen.lineWidth = 0.3 * new.f
        line.path = path(new.arrow?.line ?? [])
        head.path = path(new.arrow?.head ?? [])
        for l in [line, head] { l.lineWidth = 0.115 * new.f }
        CATransaction.commit()
        window.orderFrontRegardless()
        guard isNew, !Look.calm else { return }
        // The ring first, then the arrow from the note to it, its head last.
        let after = new.ring == nil ? 0 : 0.4
        draw(pen, 0.55, .easeInEaseOut)
        draw(line, 0.13, .linear, after: after)
        draw(head, 0.05, .linear, after: after + 0.12)
    }

    func leave() {
        guard look != nil else { return }
        look = nil
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = Look.calm ? 0 : 0.16
            window.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { self.window.orderOut(nil) } })
    }

    private func path(_ points: [CGPoint], closed: Bool = false) -> CGPath {
        let p = CGMutablePath()
        if points.isEmpty { return p }
        p.addLines(between: points.map { CGPoint(x: $0.x - area.minX, y: area.maxY - $0.y) })
        if closed { p.closeSubpath() }
        return p
    }

    private func draw(_ l: CAShapeLayer, _ seconds: Double, _ how: CAMediaTimingFunctionName, after: Double = 0) {
        let a = CABasicAnimation(keyPath: "strokeEnd")
        (a.fromValue, a.toValue, a.duration, a.timingFunction) = (0, 1, seconds, CAMediaTimingFunction(name: how))
        a.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) + after
        a.fillMode = .both
        l.add(a, forKey: "strokeEnd")
    }
}

/// All drawings on the screen. They go as soon as what they point at may have moved, and the notes stay.
@MainActor
final class Drawings {
    private var open: [Int: DrawingWindow] = [:]
    /// Notes whose drawing is over, with the place it was about.
    private var over: [Int: CGRect] = [:]
    private var watch: Any?, change: NSObjectProtocol?

    /// One drawing for each note that has one, by the note's number.
    func show(_ all: [Int: DrawingWindow.Lines], notes: Set<Int>, top: Double) {
        over = over.filter { notes.contains($0.key) }
        for (id, w) in open where all[id] == nil { w.leave(); open[id] = nil }
        for (id, look) in all where over[id] != look.thing {
            let w = open[id] ?? DrawingWindow()
            open[id] = w
            w.show(look, top: top)
        }
        follow()
    }

    /// The screen changes, so nothing points anywhere anymore.
    func clear() {
        guard !open.isEmpty else { return }
        for (id, w) in open { over[id] = w.thing; w.leave() }
        open = [:]
        follow()
    }

    /// Only while something is drawn. Sees that the user scrolls or clicks in another app, not what.
    private func follow() {
        if open.isEmpty {
            if let watch { NSEvent.removeMonitor(watch) }
            if let change { NSWorkspace.shared.notificationCenter.removeObserver(change) }
            (watch, change) = (nil, nil)
        } else if watch == nil {
            watch = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown]) { [weak self] e in
                // Two fingers that only rest on the trackpad.
                if e.type == .scrollWheel, e.scrollingDeltaX == 0, e.scrollingDeltaY == 0 { return }
                MainActor.assumeIsolated { self?.clear() }
            }
            change = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier != getpid() else { return }
                MainActor.assumeIsolated { self?.clear() }
            }
        }
    }
}
