import AppKit
import AstroCore
import SwiftUI

/// Shows the bubbles, each in a window of its own, so the space between them belongs to the app behind.
@MainActor
final class BubbleWindows {
    private let astro: Controller
    /// The bar, counted from the top left corner of the main display.
    private let bar: () -> CGRect
    /// The bar's own window, while it is on the screen. Bubbles come out from behind it.
    private let barWindow: () -> NSWindow?
    private var open: [Int: BubbleWindow] = [:]
    /// What Astro says, and the part of it that is on the screen. One card splits off after the other.
    private var all: [Bubble] = [], bubbles: [Bubble] = []
    /// Answers that began in the middle under the bar stay there while they grow.
    private var underBar: Set<Int> = []
    private var willRefresh = false
    private var field: CGRect?, next: CGRect?, window: CGRect?
    private var isAside = false
    private var watch: Task<Void, Never>?
    private var told: [Int: String] = [:]
    private let ruler = NSHostingController(rootView: AnyView(EmptyView()))
    /// Measuring text takes a moment, so each size is worked out once.
    private struct Measured { let bubble: Bubble, scale: Double, isOver: Bool, size: CGSize }
    private var sizes: [Int: Measured] = [:]
    private let drawings = Drawings()
    private var laidOut = ContinuousClock.now - .seconds(1)

    init(astro: Controller, bar: @escaping () -> CGRect, barWindow: @escaping () -> NSWindow? = { nil }) {
        (self.astro, self.bar, self.barWindow) = (astro, bar, barWindow)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lay() }
        }
    }

    /// The first bubble after a start should not wait for fonts and layers.
    func warmUp() {
        var board = Board()
        board.answer([Card(text: "Hello")], whole: true)
        board.bubbles.forEach { _ = measure($0) }
        sizes = [:]
        let r = CGRect(x: 0, y: 0, width: 100, height: 40)
        SplitWindow(CellSplit(mother: r, daughter: r.offsetBy(dx: 0, dy: 50), fromBar: true), top: 0, color: Look.card(dark: true).cgColor).play(0.1)
    }

    var windows: [BubbleWindow] { Array(open.values) }

    func show(_ now: [Bubble]) {
        let fresh = !now.isEmpty && all.isEmpty
        // An AI sends its words in many small pieces. The text takes them at once, the room for them follows ten times a second.
        let isMore = now.map(\.id) == all.map(\.id) && zip(now, all).allSatisfy { $0 == $1 || $0.arriving && $1.arriving }
        all = now
        if isMore, ContinuousClock.now - laidOut < .milliseconds(100) {
            for b in now { open[b.id]?.model.show(b) }
            refreshSoon(after: 0.1)
            return
        }
        for (id, w) in open where !now.contains(where: { $0.id == id }) {
            open[id] = nil
            told[id] = nil
            sizes[id] = nil
            underBar.remove(id)
            if w.model.isOver { astro.isReading = false }
            w.leave()
        }
        if fresh { look() }
        refresh()
        if !now.isEmpty, watch == nil {
            watch = Task { [weak self] in
                while let self, !self.all.isEmpty {
                    try? await Task.sleep(for: .seconds(1))
                    await self.follow()
                }
                self?.watch = nil
            }
        }
    }

    /// The next card splits off when the one before it is in its place and has all its text.
    private func refresh() {
        var ready: [Bubble] = [], isWaiting = false, before: BubbleModel?, isFirst = true
        for b in all {
            guard b.kind == .answer else { ready.append(b); continue }
            if let w = open[b.id] {
                w.model.show(b)
                (before, isFirst) = (w.model, false)
                ready.append(b)
            } else if isFirst || before?.isSettled == true, !isWaiting {
                (before, isFirst) = (nil, false)
                ready.append(b)
            } else { isWaiting = true }
        }
        bubbles = ready
        lay()
        bubbles.forEach(tell)
        astro.isWriting = isWaiting || open.values.contains { !$0.model.isDone }
    }

    /// Not in the middle of placing bubbles, and only once for several changes.
    private func refreshSoon(after seconds: Double = 0) {
        guard !willRefresh else { return }
        willRefresh = true
        Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            self?.willRefresh = false
            self?.refresh()
        }
    }

    /// The field in use and the control Astro goes to next stay free.
    func keepClear(_ field: CGRect?, _ next: CGRect?) {
        guard (field, next) != (self.field, self.next) else { return }
        (self.field, self.next) = (field, next)
        // Astro goes to work, so the screen changes.
        if next != nil { drawings.clear() }
        look()
        lay()
    }

    /// Out of the way of a click, and back again.
    func stepAside(_ away: Bool) {
        isAside = away
        open.values.forEach { $0.stepAside(away) }
    }

    private func look() {
        #if PRACTICE
        window = Practice.frame
        #else
        window = NSWorkspace.shared.frontmostApplication.flatMap { Eyes.front($0.processIdentifier) }
        #endif
    }

    /// The user may move the window or go to another field while they read.
    private func follow() async {
        let before = window
        look()
        if window != before { drawings.clear() }
        // A bubble that let clicks through may not notice that the mouse left.
        for w in open.values where w.model.isOver && !w.frame.contains(NSEvent.mouseLocation) { w.model.over(false) }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(), !astro.working else { if window != before { lay() }; return }
        // Nothing is asked of apps on the "never look at" list.
        let isPrivate = Privacy.hides(app: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "", added: astro.neverLook), pid = app.processIdentifier
        let cursor = isPrivate ? nil : await Task.detached { Eyes.cursorFrame(pid: pid) }.value
        if window != before || cursor != field || next != nil {
            (field, next) = (cursor, nil)
            lay()
        }
    }

    private func lay() {
        laidOut = .now
        guard !bubbles.isEmpty, let main = NSScreen.screens.first else { return drawings.show([:], notes: [], top: 0) }
        let top = main.frame.maxY
        let displays = displays(top)
        // What the question is about, if there is room beside it.
        let asked = bubbles.first { $0.kind == .question }?.near.flatMap { Placement.isSmall($0, in: displays) ? $0 : nil }
        let answers = bubbles.filter { $0.kind == .answer }
        var whole: [Int: Double] = [:]
        let items = bubbles.map { b -> Placement.Item in
            var size = measure(b)
            whole[b.id] = size.height
            // Everything with a button is shown whole.
            let isText = b.kind == .answer
            if isText { size.height = min(size.height, Placement.tallest) }
            if b.kind == .question, let asked { return .init(size: size, place: .beside(asked), squeezes: false) }
            if isText, let near = b.near { return .init(size: size, place: .about(near)) }
            if isText, open[b.id] == nil, (b.isShort && answers.count == 1) || answers.contains(where: { $0.id != b.id && underBar.contains($0.id) }) { underBar.insert(b.id) }
            if !isText || underBar.contains(b.id) { return .init(size: size, place: .underBar, squeezes: isText) }
            return .init(size: CGSize(width: Placement.width, height: size.height), place: .besideWindow)
        }
        let room = Placement.Room(displays: displays, bar: bar(), window: window, clear: [field, next, asked].compactMap { $0 }, busy: bubbles.last { !$0.busy.isEmpty }?.busy ?? [])
        var frames = Placement.place(items, in: room).map { NSRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height) }
        // Nothing runs away from the mouse. The bubble under it only gets taller, where it is.
        // A question comes first.
        if !bubbles.contains(where: { $0.kind == .question }), let i = bubbles.firstIndex(where: { open[$0.id]?.model.isOver == true }), let old = open[bubbles[i].id]?.goal, abs(old.minX - frames[i].minX) + abs(old.maxY - frames[i].maxY) > 1 {
            for (j, b) in bubbles.enumerated() { if let f = open[b.id]?.goal { frames[j] = j == i ? NSRect(x: f.minX, y: f.maxY - frames[i].height, width: f.width, height: frames[i].height) : f } }
            open[bubbles[i].id]?.orderFrontRegardless()
        }
        for (b, frame) in zip(bubbles, frames) {
            if let w = open[b.id] {
                w.model.show(b)
                w.model.scrolls = whole[b.id, default: 0] > frame.height + 1
                w.move(to: frame)
            } else {
                let w = BubbleWindow(BubbleModel(b, astro) { [weak self] in self?.refreshSoon() })
                w.model.scrolls = whole[b.id, default: 0] > frame.height + 1
                w.appearance = astro.style.look.appearance
                let from = mother(of: frame)
                open[b.id] = w
                w.enter(at: frame, from: from, top: top)
                if isAside { w.stepAside(true) }
            }
            open[b.id]?.appearance = astro.style.look.appearance
        }
        draw(top, displays)
    }

    /// The free part of each display, counted from the top.
    private func displays(_ top: Double) -> [CGRect] {
        NSScreen.screens.map { s in
            var f = s.visibleFrame
            // In full screen there is no menu bar, but there may be a notch.
            f.size.height = min(f.maxY, s.frame.maxY - s.safeAreaInsets.top) - f.minY
            return CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
        }
    }

    /// A ring around what a bubble is about, if it was wanted, and an arrow from the bubble to it.
    private func draw(_ top: Double, _ displays: [CGRect]) {
        var all: [Int: DrawingWindow.Lines] = [:]
        let f = 17 * astro.style.size.scale
        // Nothing is drawn over a question.
        for b in bubbles where b.kind == .answer && !bubbles.contains(where: { $0.kind == .question }) {
            // The bubble has to be in its place first.
            guard let thing = b.near, let w = open[b.id], w.model.isOpen, Placement.isSmall(thing, in: displays), let display = displays.first(where: { $0.intersects(thing) }) else { continue }
            let from = CGRect(x: w.goal.minX, y: top - w.goal.maxY, width: w.goal.width, height: w.goal.height)
            let ring = b.circle ? Drawing.ring(around: thing, f: f, in: display) : nil, arrow = Drawing.arrow(from: from, to: ring?.bounds ?? thing, f: f)
            if ring != nil || arrow != nil { all[b.id] = .init(ring: ring, arrow: arrow, thing: thing, f: f) }
        }
        drawings.show(all, notes: Set(bubbles.map(\.id)), top: top)
    }

    /// What a new bubble comes out of: the one right above it, or the bar.
    private func mother(of frame: NSRect) -> BubbleWindow.Mother? {
        let above = open.values.filter { w in
            let gap = w.goal.minY - frame.maxY
            return w.model.isOpen && gap > -1 && gap < 30 && w.goal.minX < frame.maxX && w.goal.maxX > frame.minX
        }
        if let w = above.min(by: { $0.goal.minY < $1.goal.minY }) { return .init(window: w, frame: w.goal, isBar: false) }
        guard let w = barWindow(), let main = NSScreen.screens.first else { return nil }
        let b = bar(), place = NSRect(x: b.minX, y: main.frame.maxY - b.maxY, width: b.width, height: b.height)
        // A window can't be on two displays at once.
        guard NSScreen.screens.contains(where: { $0.frame.contains(place) && $0.frame.contains(frame) }) else { return nil }
        return .init(window: w, frame: place, isBar: true)
    }

    private func measure(_ b: Bubble) -> CGSize {
        let scale = astro.style.size.scale, isOver = open[b.id]?.model.isOver ?? false
        if let m = sizes[b.id], m.bubble == b, m.scale == scale, m.isOver == isOver { return m.size }
        ruler.rootView = AnyView(BubbleBody(bubble: b, scale: scale, isOver: isOver).environmentObject(astro))
        let s = ruler.sizeThatFits(in: CGSize(width: Placement.width, height: 100_000))
        var size = CGSize(width: min(ceil(s.width), Placement.width), height: ceil(s.height))
        // Written text begins at the left, so its card is wide from the start and the letters never move.
        if b.kind == .answer, b.arriving { size.width = Placement.width }
        // It does not get narrower again once it can be read, so its sides stay still while text comes and buttons go.
        if let old = sizes[b.id], old.scale == scale, open[b.id]?.model.showsWords == true { size.width = max(size.width, old.size.width) }
        sizes[b.id] = Measured(bubble: b, scale: scale, isOver: isOver, size: size)
        return size
    }

    /// VoiceOver reads each bubble once, when it is whole.
    private func tell(_ b: Bubble) {
        guard b.kind != .progress, !b.arriving, told[b.id] != b.words, let w = open[b.id] else { return }
        told[b.id] = b.words
        let words = b.kind == .question ? "Astro asks: \(b.words)" : b.words
        NSAccessibility.post(element: w, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

extension BubbleStyle.Look {
    var appearance: NSAppearance? {
        switch self { case .automatic: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }
}

/// One bubble. It never takes the keyboard from the app the user is in.
@MainActor
final class BubbleWindow: NSPanel {
    let model: BubbleModel
    /// Where it is, or where it is moving to.
    private(set) var goal = NSRect.zero

    struct Mother { let window: NSWindow, frame: NSRect, isBar: Bool }
    private let card = CardView()
    private var split: SplitWindow?
    private var birth: Task<Void, Never>?, settling: Task<Void, Never>?

    init(_ model: BubbleModel) {
        self.model = model
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Astro says"
        acceptsMouseMovedEvents = true
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        // Until the card is there, macOS would draw a shadow for each letter.
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = FirstClick(rootView: BubbleView(model: model))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        card.hold(host)
        contentView = card
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func enter(at frame: NSRect, from mother: Mother?, top: Double) {
        goal = frame
        setFrame(frame, display: true)
        guard let mother, !Look.calm else {
            alphaValue = 0
            card.show()
            hasShadow = true
            model.appear()
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.2
                animator().alphaValue = 1
            }
            model.write()
            return
        }
        func flipped(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
        // Questions and short notes are quicker, since the user waits for them.
        let seconds = model.bubble.kind == .answer ? 0.68 : 0.54
        let s = SplitWindow(CellSplit(mother: flipped(mother.frame), daughter: flipped(frame), fromBar: mother.isBar), top: top, color: card.color, start: mother.isBar && card.isDark ? Look.darkBar.cgColor : nil)
        s.appearance = appearance
        s.order(.above, relativeTo: mother.window.windowNumber)
        orderFrontRegardless()
        s.play(seconds)
        split = s
        birth = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds * 0.62))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.14)) { self.model.showsWords = true }
            model.write()
            try? await Task.sleep(for: .seconds(seconds * 0.38 + 0.03))
            guard !Task.isCancelled else { return }
            card.show()
            hasShadow = true
            invalidateShadow()
            model.isOpen = true
            split?.fade()
            split = nil
            // Its place or its text may have changed on the way.
            let latest = goal
            goal = frame
            move(to: latest)
            // The next bubble waits for this one.
            model.changed()
        }
    }

    func move(to new: NSRect) {
        guard new != goal else { return }
        let old = goal
        goal = new
        // What is being born turns to its new place. Once words show, it only gets taller, or they would move.
        if let split {
            if !model.showsWords || (new.minX, new.maxY, new.width) == (old.minX, old.maxY, old.width), split.turn(to: new) { setFrame(new, display: true) }
            return
        }
        guard !Look.calm, model.isOpen else { return setFrame(new, display: true) }
        // The window is at once as tall as it needs to be, and macOS moves the card inside it. Both start from what is on the screen now,
        // which may be the middle of the movement before.
        let from = card.onScreen, top = frame.maxY, height = max(from.height, new.height)
        let start = NSRect(x: frame.midX - new.width / 2, y: top - height, width: new.width, height: height)
        let end = NSRect(x: new.minX, y: new.maxY - height, width: new.width, height: height)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0
            animator().setFrame(start, display: false)
        }
        // Nothing is drawn before the card has its movement.
        setFrame(start, display: false)
        card.change(from: from, to: new.size, 0.26)
        if start.origin != end.origin {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.32
                c.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.85, 0.3, 1)
                animator().setFrame(end, display: true)
            }
        }
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled, let self else { return }
            card.size = nil
            if frame != goal { setFrame(goal, display: true) }
            card.needsLayout = true
            invalidateShadow()
        }
    }

    func leave() {
        ignoresMouseEvents = true
        birth?.cancel()
        settling?.cancel()
        split?.fade()
        split = nil
        model.stop()
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.18
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { self.orderOut(nil) } })
    }

    func stepAside(_ away: Bool) {
        ignoresMouseEvents = away
        NSAnimationContext.runAnimationGroup { c in
            c.duration = away ? 0.05 : 0.25
            animator().alphaValue = away ? 0.15 : 1
            split?.animator().alphaValue = away ? 0.15 : 1
        }
    }
}

/// The plain card behind the words. Its size is animated by macOS, so it stays smooth whatever Astro does.
private final class CardView: NSView {
    private let card = CALayer()
    /// The words are only seen on the card, also while it changes its size.
    private let edge = CALayer(), words = NSView()
    /// While the card changes its size: the size it is going to have. Otherwise it fills the window.
    var size: CGSize?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for l in [card, edge] { l.cornerCurve = .continuous }
        card.zPosition = -1
        card.isHidden = true
        layer?.addSublayer(card)
        edge.backgroundColor = .black
        words.autoresizingMask = [.width, .height]
        words.wantsLayer = true
        words.layer?.mask = edge
        addSubview(words)
    }
    func hold(_ view: NSView) { words.addSubview(view) }
    required init?(coder: NSCoder) { nil }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    var color: CGColor { Look.card(dark: isDark).cgColor }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    func show() {
        still {
            card.backgroundColor = color
            card.isHidden = false
        }
    }

    override func layout() {
        super.layout()
        still {
            let s = size ?? bounds.size
            for l in [card, edge] {
                l.frame = CGRect(x: (bounds.width - s.width) / 2, y: bounds.height - s.height, width: s.width, height: s.height)
                l.cornerRadius = min(CellSplit.radius, s.height / 2)
            }
        }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        still { card.backgroundColor = color }
    }

    /// How big it looks at this moment.
    var onScreen: CGSize { (card.presentation() ?? card).bounds.size }

    /// The upper edge stays where it is.
    func change(from old: CGSize, to new: CGSize, _ seconds: Double) {
        size = new
        needsLayout = true
        layoutSubtreeIfNeeded()
        guard old != new else { return }
        for (key, from, to) in [("bounds.size.width", old.width, new.width), ("bounds.size.height", old.height, new.height), ("position.y", bounds.height - old.height / 2, bounds.height - new.height / 2)] {
            let a = CABasicAnimation(keyPath: key)
            (a.fromValue, a.toValue, a.duration) = (from, to, seconds)
            a.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.85, 0.3, 1)
            for l in [card, edge] { l.add(a, forKey: key) }
        }
    }
}

/// The first click works, even though Astro is never the active app.
private final class FirstClick: NSHostingView<BubbleView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class BubbleModel: ObservableObject {
    @Published private(set) var bubble: Bubble
    @Published var scrolls = false
    /// Its own card is there. Until then the drawing of the dividing cell stands in for it.
    var isOpen = false
    @Published var showsWords = false
    @Published private(set) var isOver = false
    /// Only the words watch it, so nothing else is worked out again for each frame.
    let pen = Pen()
    let astro: Controller
    private let resize: () -> Void
    private var hand: Task<Void, Never>?
    private var mayWrite = false

    init(_ bubble: Bubble, _ astro: Controller, resize: @escaping () -> Void) {
        (self.bubble, self.astro, self.resize) = (bubble, astro, resize)
        pen.typist.aim(bubble.text, whole: !bubble.arriving)
    }

    private var isWritten: Bool { bubble.kind == .answer }
    var isDone: Bool { !isWritten || (pen.typist.isDone && isOpen) }
    /// It is in its place and gets no more text, so the next bubble may split off.
    var isSettled: Bool { isOpen && !bubble.arriving }

    func appear() { (isOpen, showsWords) = (true, true) }

    func show(_ new: Bubble) {
        guard new != bubble else { return }
        bubble = new
        pen.typist.aim(new.text, whole: !new.arriving)
        if mayWrite { write() }
    }

    /// Writes the text at a calm speed until all that came is there.
    func write() {
        mayWrite = true
        guard isWritten, hand == nil else { return }
        if Look.calm {
            pen.typist.jump()
            resize()
            return
        }
        hand = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(12), tolerance: .zero)
                guard let self, !Task.isCancelled else { return }
                let now = ContinuousClock.now
                pen.typist.tick(min(0.1, (now - last) / .seconds(1)))
                last = now
                if pen.typist.isStill { break }
            }
            self?.hand = nil
            self?.resize()
        }
    }

    func stop() { hand?.cancel() }
    func changed() { resize() }

    func over(_ yes: Bool) {
        guard yes != isOver else { return }
        isOver = yes
        astro.isReading = yes
        resize()
    }
    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(bubble.words, forType: .string)
    }
}

/// What of an answer is written so far.
@MainActor
final class Pen: ObservableObject { @Published var typist = Typist() }

/// The words of a bubble, as big as its window.
struct BubbleView: View {
    @ObservedObject var model: BubbleModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let words = BubbleBody(bubble: model.bubble, scale: model.astro.style.size.scale, isOver: model.isOver, pen: model.bubble.kind == .answer ? model.pen : nil, model: model)
        let shape = RoundedRectangle(cornerRadius: CellSplit.radius, style: .continuous)
        Group {
            if model.scrolls {
                ScrollView { words }
                    .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .black.opacity(0.25), location: 1)], startPoint: .top, endPoint: .bottom) }
            } else { words }
        }
        // Text that is still taller than the card begins at the top.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
        .opacity(model.showsWords ? 1 : 0)
        .clipShape(shape)
        .contentShape(shape)
        .onHover { model.over($0) }
        .environmentObject(model.astro)
    }
}

/// What a bubble says. The same view is measured before it is shown.
struct BubbleBody: View {
    let bubble: Bubble
    let scale: Double
    let isOver: Bool
    var pen: Pen?
    var model: BubbleModel?
    @EnvironmentObject private var astro: Controller

    var body: some View {
        VStack(alignment: .leading, spacing: 5 * scale) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12.5 * scale, weight: .semibold)).foregroundStyle(.orange).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 3 * scale) {
                    if bubble.kind == .question { heading("Shall I do this?") }
                    if !bubble.title.isEmpty { heading(bubble.title) }
                    if !bubble.text.isEmpty || bubble.arriving {
                        Words(text: bubble.text, size: 13.5 * scale, pen: pen)
                            .lineLimit(bubble.kind == .progress ? 1 : nil)
                            // The newest words matter most while the user talks.
                            .truncationMode(.head)
                    }
                }
            }
            if bubble.kind == .question {
                HStack(spacing: 8) {
                    Button("Not now") { astro.answer(false) }.buttonStyle(PillButton(strong: false))
                    Button("Go ahead") { astro.answer(true) }.buttonStyle(PillButton(strong: true))
                }
                .padding(.top, 4)
            } else if let offer = bubble.offer {
                Button(offer == .allow ? "Allow…" : "Open Astro") {
                    astro.closeBubble(bubble)
                    if offer == .allow { astro.allow() } else { astro.openWindow() }
                }
                .buttonStyle(PillButton(strong: true))
                .padding(.top, 4)
            }
            if isOver || bubble.pinned, bubble.kind == .answer || bubble.kind == .problem {
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    if isOver { tool("doc.on.doc", "Copy") { model?.copy() } }
                    tool(bubble.pinned ? "pin.fill" : "pin", bubble.pinned ? "Unpin" : "Pin") { astro.pinBubble(bubble) }
                    if isOver { tool("xmark", "Close") { astro.closeBubble(bubble) } }
                }
                .frame(minWidth: 96)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, bubble.kind == .progress ? 8 : 10)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if bubble.kind == .answer || bubble.kind == .problem {
                Button("Copy") { model?.copy() }
                Button(bubble.pinned ? "Unpin" : "Pin") { astro.pinBubble(bubble) }
                Button("Close") { astro.closeBubble(bubble) }
            }
        }
    }

    private func heading(_ t: String) -> some View {
        Text(verbatim: t).font(.system(size: 13.5 * scale, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    private var symbol: String? {
        switch bubble.kind {
        case .problem: "exclamationmark.triangle.fill"
        case .progress, .question, .answer: nil
        }
    }

    private func tool(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(Springy())
        .foregroundStyle(.secondary)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// Plain text that flows in while it is written. `verbatim` shows what was written: no links, no styles.
private struct Words: View {
    let text: String
    let size: Double
    let pen: Pen?

    var body: some View {
        Group {
            if let pen { Flowing(text: text, size: size, pen: pen) } else { Text(verbatim: text).font(.system(size: size)) }
        }
        .lineSpacing(2)
        .accessibilityLabel(Text(verbatim: text))
    }
}

/// All the text has its place from the beginning. Only how strong each letter is changes, so no line ever moves.
private struct Flowing: View {
    let text: String
    let size: Double
    @ObservedObject var pen: Pen
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let t = pen.typist
        if #available(macOS 15.0, *) {
            Text(verbatim: text).font(.system(size: size)).textRenderer(Ink(shown: t.isDone ? .infinity : t.shown, letters: t.letters.count))
        } else {
            letters(t).font(.system(size: size))
        }
    }

    private func letters(_ t: Typist) -> Text {
        guard !t.isDone else { return Text(verbatim: text) }
        let (solid, fading) = t.parts, ink = scheme == .dark ? Color.white : Color.black
        var all = AttributedString(String(t.letters[..<solid]))
        for i in fading {
            var one = AttributedString(String(t.letters[i]))
            one.foregroundColor = ink.opacity(t.strength(i))
            all += one
        }
        var rest = AttributedString(String(t.letters[max(solid, fading.upperBound)...]))
        rest.foregroundColor = .clear
        return Text(all + rest)
    }
}

/// Draws the letters that are written, the newest ones still faint.
@available(macOS 15.0, *)
private struct Ink: TextRenderer {
    let shown: Double, letters: Int

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let counts = layout.map { line in line.reduce(0) { $0 + $1.count } }
        // Some letters share a glyph, so both are counted as parts of the whole.
        let each = Double(letters) / Double(max(counts.reduce(0, +), 1))
        var before = 0
        for (line, count) in zip(layout, counts) {
            defer { before += count }
            if Double(before + count) * each <= shown - Typist.fade { context.draw(line); continue }
            if Double(before) * each >= shown { return }
            var i = before
            for run in line {
                for glyph in run {
                    let strength = min(1, max(0, (shown - Double(i) * each) / Typist.fade))
                    i += 1
                    guard strength > 0 else { continue }
                    var one = context
                    one.opacity = strength
                    one.draw(glyph)
                }
            }
        }
    }
}
