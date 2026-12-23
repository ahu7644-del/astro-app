import AppKit
import AstroCore

/// Astro's pointer next to the user's own: small while Astro rests, in full size while it listens or works.
/// It is only a picture. Clicks pass through it, and it draws nothing while the mouse stands still.
@MainActor
final class Companion: NSObject {
    private typealias P = Look.Pointer
    private static let size = CGSize(width: 90, height: 90), spot = CGPoint(x: 30, y: 60)

    private let window: NSPanel
    private let arrow = CALayer()
    private var follow: Follow
    private var link: CADisplayLink?
    private var last = 0.0
    private var ears: [Any] = []
    /// macOS does not report every move over Astro's own windows, so the place is also looked up now and then.
    private var watch: Timer?
    private var seen = CGPoint.zero

    /// The user wants to see it.
    var isOn = false { didSet { if isOn != oldValue { isOn ? listen() : deafen(); update() } } }
    /// Astro listens or works.
    var isActive = false { didSet { if isActive != oldValue { grow(); run() } } }
    /// Astro's working pointer is on the screen, so there is no second one.
    var isAway = false { didSet { if isAway != oldValue { update() } } }

    /// Where its tip is on the screen, when it can be seen.
    var tip: CGPoint? { isOn && !isAway ? follow.place : nil }

    override init() {
        window = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        follow = Follow(at: NSEvent.mouseLocation, pull: P.follow)
        super.init()
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.alphaValue = 0
        let stage = NSView(frame: CGRect(origin: .zero, size: Self.size))
        stage.wantsLayer = true
        stage.setAccessibilityElement(false)
        window.contentView = stage
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        arrow.contents = Pointer.drawArrow(scale: scale)
        arrow.contentsScale = scale
        arrow.minificationFilter = .trilinear
        arrow.bounds = CGRect(origin: .zero, size: Pointer.canvas)
        arrow.anchorPoint = CGPoint(x: Pointer.tip.x / Pointer.canvas.width, y: 1 - Pointer.tip.y / Pointer.canvas.height)
        arrow.position = Self.spot
        arrow.setValue(P.small, forKeyPath: "transform.scale")
        stage.layer?.addSublayer(arrow)
    }

    private var goal: CGPoint {
        let m = NSEvent.mouseLocation, by = P.beside(isActive ? 1 : P.small)
        return CGPoint(x: m.x + by.dx, y: m.y + by.dy)
    }

    private func listen() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let e = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in MainActor.assumeIsolated { self?.run() } }) { ears.append(e) }
        if let e = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] e in MainActor.assumeIsolated { self?.run() }; return e }) { ears.append(e) }
        let t = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = 0.04
        RunLoop.main.add(t, forMode: .common)
        watch = t
    }
    private func look() {
        let m = NSEvent.mouseLocation
        if m != seen { run() }
        seen = m
    }
    private func deafen() {
        watch?.invalidate()
        watch = nil
        ears.forEach(NSEvent.removeMonitor)
        ears = []
    }

    private func update() {
        let shows = isOn && !isAway
        if shows {
            if window.alphaValue < 0.05 { follow = Follow(at: goal, pull: P.follow) }
            place()
            window.orderFrontRegardless()
        } else { rest() }
        NSAnimationContext.runAnimationGroup({ c in
            // The working pointer takes over from here, so this one is gone at once.
            c.duration = isAway ? 0 : 0.25
            window.animator().alphaValue = shows ? 1 : 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !(self.isOn && !self.isAway) else { return }
                self.window.orderOut(nil)
            }
        })
    }

    private func grow() {
        let size = isActive ? 1 : P.small
        let a = CASpringAnimation(perceptualDuration: 0.35, bounce: Look.calm ? 0 : 0.15)
        a.keyPath = "transform.scale"
        a.fromValue = arrow.presentation()?.value(forKeyPath: "transform.scale") ?? arrow.value(forKeyPath: "transform.scale")
        a.toValue = size
        a.duration = a.settlingDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.setValue(size, forKeyPath: "transform.scale")
        CATransaction.commit()
        arrow.add(a, forKey: "size")
    }

    // MARK: - Following

    private func run() {
        guard link == nil, isOn, !isAway, let stage = window.contentView else { return }
        let l = stage.displayLink(target: self, selector: #selector(frame))
        last = CACurrentMediaTime()
        l.add(to: .main, forMode: .common)
        link = l
    }
    private func rest() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ l: CADisplayLink) {
        let now = l.targetTimestamp, time = min(0.05, max(0.001, now - last))
        last = now
        let moves = follow.step(to: goal, time)
        place()
        if !moves { rest() }
    }

    private func place() {
        window.setFrameOrigin(CGPoint(x: follow.place.x - Self.spot.x, y: follow.place.y - Self.spot.y))
    }
}
