import AppKit
import ApplicationServices
import AstroCore
import Carbon.HIToolbox
import ScreenCaptureKit

/// Astro's eyes and hands on this Mac.
@MainActor
final class MacBody: Body {
    /// Put on every event Astro makes, to tell them from the user's own.
    nonisolated static let mark: Int64 = 0x4153_5452_4F

    let pointer = Pointer()
    var sendsPictures = true
    /// The user's own "never look" entries.
    var neverLook: [String] = []
    /// Called before typing, so keys reach the app behind the panel.
    var releaseKeyboard: () -> Void = {}
    /// Moves Astro's bar off the screen's top while a click goes there.
    var stepAside: (Bool) -> Void = { _ in }
    var keepClear: (_ field: CGRect?, _ next: CGRect?) -> Void = { _, _ in }
    private var field: CGRect?

    private var controls: [Int: AXUIElement] = [:]
    private var pid: pid_t = 0
    private var hidden: @Sendable (String) -> Bool = { _ in false }
    /// The last step may have opened something that takes a moment to appear.
    private var mayLoad = false
    private var lastUserAction = Date.distantPast
    /// Who switched apps, the user or Astro.
    private var front = FrontWatch()
    /// Seconds of steady mouse or keyboard use after which Astro stops waiting and says so.
    static let patience = 10.0
    private var aside: Task<Void, Never>?

    init() {
        Eyes.limitWaiting()
        // ponytail: lives as long as the app, so nobody removes it.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { if let app { self?.front.changed(to: app) } }
        }
    }

    /// Command alone may switch apps, but it is no reason to wait. With scrolling it is the other way round.
    func userActed(waits: Bool, switches: Bool) {
        if waits { lastUserAction = Date() }
        if switches { front.userActed() }
    }

    func goOn() { front.settle(in: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0) }

    // MARK: - Looking

    func look() async throws -> Scene { try await look(picture: sendsPictures) }
    /// Without a picture, for requests that need no AI.
    func quickLook() async throws -> Scene { try await look(picture: false) }

    private func look(picture: Bool) async throws -> Scene {
        try Task.checkCancellation()
        if front.isTaken { throw UserTookOver() }
        guard let app = NSWorkspace.shared.frontmostApplication else { return Scene(app: "Nothing") }
        let who = app.processIdentifier == pid ? nil : front.last
        pid = app.processIdentifier
        controls = [:]
        if pid == getpid() { return Scene(app: "Astro’s own settings (open another app to work in it)") }
        let target = pid, never = neverLook, name = app.localizedName ?? "App", bundle = app.bundleIdentifier ?? ""
        let browser = Privacy.isBrowser(bundle)
        // Nobody can tell what a browser's other windows show, so none of them is photographed.
        @Sendable func hides(_ window: String) -> Bool { browser || Privacy.hides(app: name, bundleID: bundle, window: window, added: never) }
        @Sendable func isPrivate() -> Bool {
            Privacy.hides(app: name, bundleID: bundle, window: Eyes.wholeTitle(pid: target), page: browser ? Eyes.page(pid: target) : "", added: never)
        }
        func nothing() -> Scene { var s = Scene(app: name, bundleID: bundle); s.isPrivate = true; controls = [:]; return s }
        // Asked before anything is read.
        if await Task.detached(priority: .userInitiated, operation: isPrivate).value { return nothing() }
        hidden = { hides($0) }
        // An AI that sees half a page thinks that something is missing, and gives up or asks to wait.
        let fresh = mayLoad
        mayLoad = false
        if fresh, browser {
            _ = await Task.detached(priority: .userInitiated) {
                for _ in 0..<30 where Eyes.isLoading(pid: target) { try? await Task.sleep(for: .milliseconds(80)) }
            }.value
            try Task.checkCancellation()
        }
        // Reading and photographing at the same time takes half as long.
        async let reading = Task.detached(priority: .userInitiated) { () -> Eyes.Seen in
            var seen = Eyes.read(pid: target)
            for _ in 0..<4 where fresh && seen.elements.count < 2 && seen.text.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
                seen = Eyes.read(pid: target)
            }
            return seen
        }.value
        // macOS sometimes never delivers a picture. The text alone is better than no answer.
        async let photo = picture && Permissions.canSee ? Self.within(4) { await Eyes.picture(pid: target, hides: { hides($0) }) } ?? nil : nil
        let (seen, shot) = await (reading, photo)
        try Task.checkCancellation()
        // The page may have changed meanwhile.
        if await Task.detached(priority: .userInitiated, operation: isPrivate).value { return nothing() }
        controls = seen.controls
        var scene = Scene(app: name, bundleID: bundle, window: seen.window,
                          elements: seen.elements, text: seen.text)
        field = scene.focused?.frame
        keepClear(field, nil)
        scene.mainButton = seen.mainButton
        scene.menus = seen.menus
        scene.selection = seen.selection
        scene.mouse = CGEvent(source: nil)?.location
        scene.busy = seen.busy
        scene.broughtBy = who
        // Nothing is shown while the cursor is in a password field, and such fields are always covered.
        if let shot, scene.focused?.secure != true, let data = shot.covering(seen.elements.filter(\.secure).map(\.frame)) {
            scene.image = data
            scene.imageSize = shot.size
            scene.screen = shot.area
        }
        return scene
    }

    // MARK: - Doing

    func perform(_ action: Action, in scene: Scene) async throws -> Effect {
        #if PRACTICE
        guard Practice.isInFront else { throw CommandError("The practice build only works in its own window.") }
        #endif
        // The user's hands go first.
        let came = Date()
        try await waitForUser()
        let waited = Date().timeIntervalSince(came)
        front.astroBegan()
        defer { front.astroEnded() }
        var effect: Effect
        switch action {
        case .openApp, .openLink, .press, .clickPoint, .click, .menu: mayLoad = true
        case .keys(let k) where k.key == "return" || k.modifiers.contains(.command): mayLoad = true
        default: break
        }
        do { effect = try await carryOut(action, scene) } catch let e as CommandError {
            pointer.say(String(e.message.prefix(60)), style: .blocked)
            throw e
        }
        if waited > 0.2 { effect.how += (effect.how.isEmpty ? "" : ", ") + "waited \(Int(waited * 1000)) ms for your mouse or keyboard" }
        return effect
    }

    private func waitForUser(typed: String = "") async throws {
        let came = Date()
        if came.timeIntervalSince(lastUserAction) < 1.2 { pointer.say("Waiting for you", style: .waiting) }
        while Date().timeIntervalSince(lastUserAction) < 1.2 {
            if Date().timeIntervalSince(came) > Self.patience { throw UserTookOver(typed: typed) }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        if front.isTaken { throw UserTookOver(typed: typed) }
    }

    private func carryOut(_ action: Action, _ scene: Scene) async throws -> Effect {
        switch action {
        case .openApp(let name):
            try await open(name)
            return Effect("opened")
        case .openLink(let url):
            guard let safe = Links.safe(url.absoluteString), NSWorkspace.shared.open(safe) else { throw CommandError("The link did not open.") }
            try await pause(600)
            return Effect("opened")
        case .wait(let seconds):
            try await Task.sleep(for: .seconds(seconds))
            return Effect()
        case .press(let id): return try await press(id, scene)
        case .focus(let id):
            try checkFront()
            let (control, frame) = try live(id, scene)
            let middle = CGPoint(x: frame.midX, y: frame.midY)
            keepClear(field, frame)
            await pointer.go(to: middle, label: Safety.describe(action, in: scene), around: frame)
            try Task.checkCancellation()
            if AXUIElementSetAttributeValue(control, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success, Eyes.hasFocus(control) { return Effect("focused directly", changed: true) }
            try await clearTheWay(to: middle, for: control)
            try await click(middle)
            for _ in 0..<10 where !Eyes.hasFocus(control) { try await pause(30) }
            return Effect("clicked", changed: Eyes.hasFocus(control) ? true : nil)
        case .clickPoint(let x, let y, let target): return try await clickPoint(x, y, target, scene)
        case .click(let kind, let spot): return try await click(kind, spot, scene)
        case .menu(let path): return try await choose(path, scene)
        case .type(let text):
            try prepareKeyboard(scene, sends: text.contains(where: \.isNewline))
            pointer.say("Typing", style: .typing)
            try await type(text)
            return Effect("typed")
        case .keys(let combo):
            try prepareKeyboard(scene, sends: combo.key == "return")
            pointer.say(Safety.describe(action, in: scene))
            try press(combo)
            try await pause(120)
            return Effect("pressed keys")
        case .scroll(let direction, let pages):
            try checkFront()
            try await scroll(direction, pages)
            return Effect("scrolled")
        }
    }

    // MARK: - Clicking

    /// Presses a control from the list. macOS can do that without the mouse, so nothing on top of it matters.
    private func press(_ id: Int, _ scene: Scene) async throws -> Effect {
        try checkFront()
        let (control, frame) = try live(id, scene)
        let risky = scene.element(id).map { Safety.isRisky($0.name) || $0.isNameless } ?? true
        // It had no name when it was seen. Now that it has one, the user decides.
        if scene.wasNotAsked, Safety.isRisky(Eyes.name(control)) {
            throw CommandError("That button needs the user’s yes. Add \"careful\":true.")
        }
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        let watch = Watch(pid: pid, control: control, hides: hidden)
        keepClear(field, frame)
        await pointer.go(to: middle, label: Safety.describe(.press(id), in: scene), around: frame)
        await watch.ready(careful: risky)
        try Task.checkCancellation()
        try checkFront()
        if Eyes.can(control, kAXPressAction) {
            pointer.press()
            let (answer, changed) = await pressDirectly(control, watch)
            switch answer {
            case .success?, .cannotComplete?, nil: return Effect("pressed directly", changed: changed)
            // The app says it did nothing. Only then is the mouse tried, and never for something with a lasting effect.
            default:
                if changed == true { return Effect("pressed directly", changed: true) }
                if risky { throw CommandError("The app did not take the press.", mayHaveHappened: true) }
            }
        }
        try await clearTheWay(to: middle, for: control)
        try await click(middle)
        return Effect("clicked", changed: await watch.changed())
    }

    /// Clicks a spot in the picture. What is there now has to fit what the AI saw.
    private func clickPoint(_ x: Double, _ y: Double, _ target: String, _ scene: Scene) async throws -> Effect {
        try checkFront()
        guard let p = scene.screenPoint(x: x, y: y) else { throw CommandError("That spot is outside the screenshot.") }
        let action = Action.clickPoint(x: x, y: y, target: target), pid = pid
        // The app's own control at the spot, also when another app covers it.
        let there = await Self.within(0.6) { Eyes.hit(p, in: pid) } ?? nil
        if let there, let d = Eyes.describe(there) {
            if d.secure { throw CommandError("Password fields are for the user.") }
            let deepest = Eyes.name(there), button = await Self.button(at: there)
            if let name = Safety.isRisky(deepest) ? deepest : button {
                let isNew: Bool
                // In auto mode a nameless button may go without a question, a risky one never.
                if case .go = Safety.check(action, in: scene) { isNew = true } else { isNew = scene.wasNotAsked && name != Safety.namelessButton }
                if isNew { throw Self.unasked(name) }
            }
        }
        let watch = Watch(pid: pid, control: there, hides: hidden)
        keepClear(field, CGRect(x: p.x - 20, y: p.y - 20, width: 40, height: 40))
        await pointer.go(to: p, label: Safety.describe(action, in: scene))
        await watch.ready(careful: Safety.isRisky(target))
        try Task.checkCancellation()
        try checkFront()
        do { try await clearTheWay(to: p, for: nil) } catch let blocked as CommandError {
            guard let there, let control = Eyes.pressable(there) else { throw blocked }
            pointer.press()
            let (answer, changed) = await pressDirectly(control, watch)
            if answer == .success || changed == true { return Effect("pressed directly, because another window covers it", changed: changed) }
            throw blocked
        }
        try await click(p)
        return Effect("clicked", changed: await watch.changed())
    }

    private static func unasked(_ name: String) -> CommandError {
        CommandError("That spot is “\(name.prefix(60))”, which needs the user’s yes. Use “\(name.prefix(200))” as the target.")
    }

    /// The button around a spot that needs a yes, when there is one.
    private static func button(at e: AXUIElement) async -> String? {
        let start = Held(e)
        return await within(0.6) { () -> String? in
            var chain: [Element] = [], now: AXUIElement? = start.element
            for _ in 0..<4 {
                guard let c = now, let d = Eyes.describe(c) else { break }
                chain.append(Element(id: 0, role: d.role, label: d.label, value: d.label.isEmpty && !d.secure ? Eyes.name(c) : ""))
                if Safety.isText(d) || ["button", "menu button", "menu item"].contains(d.role) || Eyes.can(c, kAXPressAction) { return Safety.buttonAt(chain) }
                var up: CFTypeRef?
                guard AXUIElementCopyAttributeValue(c, kAXParentAttribute as CFString, &up) == .success, let up, CFGetTypeID(up) == AXUIElementGetTypeID() else { break }
                now = (up as! AXUIElement)
            }
            // Nothing around it can be pressed.
            return Safety.buttonAt(Array(chain.prefix(1)))
        } ?? nil
    }

    /// A double click opens things, a right click opens their menu. Both need the mouse.
    private func click(_ kind: Action.Click, _ spot: Action.Spot, _ scene: Scene) async throws -> Effect {
        try checkFront()
        let p: CGPoint, control: AXUIElement?, frame: CGRect
        switch spot {
        case .control(let id):
            let (c, f) = try live(id, scene)
            (p, control, frame) = (CGPoint(x: f.midX, y: f.midY), c, f)
        case .point(let x, let y, _):
            guard let at = scene.screenPoint(x: x, y: y) else { throw CommandError("That spot is outside the screenshot.") }
            let pid = pid
            (p, frame) = (at, CGRect(x: at.x - 20, y: at.y - 20, width: 40, height: 40))
            control = (await Self.within(0.6) { Eyes.hit(at, in: pid).map(Held.init) } ?? nil)?.element
        }
        if let control {
            if Eyes.describe(control)?.secure == true { throw CommandError("Password fields are for the user.") }
            // The name may be another one than the AI and the user saw.
            if kind == .double, case .go = Safety.check(.click(kind, on: spot), in: scene) {
                let deepest = Eyes.name(control), button = await Self.button(at: control)
                if let name = Safety.isRisky(deepest) ? deepest : button { throw Self.unasked(name) }
            }
        }
        let watch = Watch(pid: pid, control: control, hides: hidden)
        keepClear(field, frame)
        await pointer.go(to: p, label: Safety.describe(.click(kind, on: spot), in: scene), around: frame)
        await watch.ready(careful: false)
        try Task.checkCancellation()
        try checkFront()
        try await clearTheWay(to: p, for: nil)
        try await click(p, kind)
        return Effect(kind == .double ? "double-clicked" : "right-clicked", changed: await watch.changed())
    }

    /// Runs a command of the menu bar, without opening the menu.
    private func choose(_ path: [String], _ scene: Scene) async throws -> Effect {
        try checkFront()
        releaseKeyboard()
        let pid = pid
        // Edit > Paste and AutoFill would fill it in.
        if IsSecureEventInputEnabled() || Eyes.passwordHasFocus(pid: pid) { throw CommandError("A password field has the cursor. That part is for the user.") }
        let found = await Self.within(2) { Result { try Eyes.menuItem(pid: pid, path: path) } }
        guard let found else { throw CommandError("The menu bar did not answer.") }
        let (item, names) = try found.get()
        // "Move" may turn out to be "Move to Trash", which nobody was asked about.
        if case .go = Safety.check(.menu(path), in: scene), Safety.check(.menu(names), in: scene) != .go {
            throw CommandError("That is “\(names.joined(separator: " > "))”, which needs the user’s yes. Use its full name.")
        }
        pointer.say(names.last ?? "Menu")
        let watch = Watch(pid: pid, control: nil, hides: hidden)
        await watch.ready(careful: false)
        try Task.checkCancellation()
        try checkFront()
        let (answer, changed) = await pressDirectly(item.element, watch)
        if let answer, answer != .success, answer != .cannotComplete, changed != true { throw CommandError("The app did not take that menu command.", mayHaveHappened: true) }
        // Many commands, such as Copy, show nothing.
        return Effect("chose from the menu", changed: changed == true ? true : nil)
    }

    /// Asks the app to press a control. Some apps answer only when the dialog that opened is
    /// closed again, so the answer is not waited for once something changed.
    private func pressDirectly(_ control: AXUIElement, _ watch: Watch) async -> (AXError?, Bool?) {
        let c = Held(control)
        let press = Task.detached(priority: .userInitiated) { AXUIElementPerformAction(c.element, kAXPressAction as CFString) }
        let changed = await watch.changed()
        return (changed == true ? .success : await Self.within(0.3) { await press.value }, changed)
    }

    /// Makes sure that a click at a spot lands in the app, and on `control` when it is given.
    /// What is in the way is moved if it is Astro's own, and named if it is not.
    private func clearTheWay(to p: CGPoint, for control: AXUIElement?) async throws {
        let target = pid
        for round in 0..<4 {
            let passable = Set(NSApp.windows.filter(\.ignoresMouseEvents).map(\.windowNumber))
            switch Clicks.top(at: p, target: target, own: getpid(), panes: Eyes.panes(at: p, except: passable), hit: Eyes.owner(at: p)) {
            case .clear:
                guard let control, let hit = (await Self.within(0.5) { Eyes.hit(p).map(Held.init) } ?? nil)?.element, !Eyes.belong(hit, control) else { return }
                // Something of the same app is on top: a menu, a sheet, or the edge of a scrolled list.
                if round == 0, Eyes.can(control, "AXScrollToVisible") {
                    AXUIElementPerformAction(control, "AXScrollToVisible" as CFString)
                    try await pause(120)
                    continue
                }
                let name = Eyes.describe(hit).map { $0.label.isEmpty ? "a \($0.role)" : "“\($0.label.prefix(40))”" } ?? "something else"
                throw CommandError("\(name) covers that control.")
            case .astro:
                try await letThrough(at: p)
            case .other(let name):
                if round > 0 { throw CommandError("\(name) covers that spot.") }
                Eyes.raise(pid: target)
                try await pause(80)
            }
        }
        throw CommandError("Astro’s own window covers that spot.")
    }

    /// Astro's bar and bubbles let clicks and scrolling through for a moment.
    private func letThrough(at p: CGPoint) async throws {
        stepAside(true)
        aside?.cancel()
        aside = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self?.stepAside(false) }
        }
        // It takes about 10 ms until clicks really go through.
        for _ in 0..<20 where Eyes.owner(at: p) == getpid() { try await pause(5) }
    }

    private func pause(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }

    private func checkFront() throws {
        if front.isTaken { throw UserTookOver() }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, pid != getpid() else {
            throw CommandError("Another app is in front now. Look at the new screen.")
        }
    }

    /// The control as it is now. It must still be what the AI saw.
    private func live(_ id: Int, _ scene: Scene) throws -> (AXUIElement, CGRect) {
        guard let control = controls[id], let before = scene.element(id), let now = Eyes.describe(control),
              now.label == before.label, now.role == before.role,
              // A button with its name inside may say something else by now.
              !before.label.isEmpty || before.name.isEmpty || before.name == now.value || before.name == Eyes.name(control) else { throw CommandError("That control is gone or has changed.") }
        if now.secure { throw CommandError("Password fields are for the user.") }
        if !now.enabled { throw CommandError("That control is disabled.") }
        return (control, now.frame)
    }

    private func prepareKeyboard(_ scene: Scene, sends: Bool) throws {
        try checkFront()
        releaseKeyboard()
        if IsSecureEventInputEnabled() || Eyes.passwordHasFocus(pid: pid) { throw CommandError("A password field has the cursor. That part is for the user.") }
        if sends, Eyes.windowTitle(pid: pid) != scene.window { throw CommandError("The window changed. Look at the new screen before pressing Return.") }
    }

    private func open(_ name: String) async throws {
        var url = AppFinder.shared.find(name)
        if url == nil { AppFinder.shared.refresh(); url = AppFinder.shared.find(name) }
        guard let url else { throw CommandError("No app called \(name) is installed.") }
        // A slow app must not hold up everything, and not a stop either.
        let answer: pid_t?? = await Self.within(20) {
            let options = NSWorkspace.OpenConfiguration()
            options.activates = true
            return try? await NSWorkspace.shared.openApplication(at: url, configuration: options).processIdentifier
        }
        try Task.checkCancellation()
        guard let answer else { throw CommandError("\(name) is taking very long to open.", mayHaveHappened: true) }
        guard let opened = answer else { throw CommandError("\(name) did not open.") }
        for _ in 0..<50 {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == opened { break }
            try await pause(80)
        }
        // Even when the user clicked meanwhile, this switch was Astro's own.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == opened { front.settle(in: opened) }
        // Ready as soon as it has a window.
        for _ in 0..<20 where Eyes.windowFrame(pid: opened) == nil { try await pause(60) }
        try await pause(100)
    }

    private func post(_ event: CGEvent?) throws {
        guard let event else { throw CommandError("macOS did not let Astro act.") }
        event.setIntegerValueField(.eventSourceUserData, value: Self.mark)
        event.post(tap: .cghidEventTap)
    }

    /// The time, the language and the apps of this Mac. Speech gets names wrong, and the AI can tell from these which was meant.
    func surroundings() -> String {
        let now = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }.compactMap(\.localizedName)
        let others = AppFinder.shared.names.filter { !open.contains($0) }
        return "About this Mac, for information: it is \(now) (\(TimeZone.current.identifier)), and its language is \(Locale.current.identifier). Open apps: \(open.prefix(30).joined(separator: ", ")). Other installed apps: \(others.prefix(120).joined(separator: ", "))."
    }

    /// What the user may say next: apps, and names in the window in front. Nothing is read from private apps and password fields.
    func likelyWords(within seconds: Double) async -> [String] {
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName)
        var screen: [String] = []
        if Permissions.canControl, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() {
            let target = app.processIdentifier, never = neverLook, name = app.localizedName ?? "App", bundle = app.bundleIdentifier ?? ""
            let browser = Privacy.isBrowser(bundle)
            screen = await Self.within(seconds) { () -> [String] in
                guard !Privacy.hides(app: name, bundleID: bundle, window: Eyes.wholeTitle(pid: target), page: browser ? Eyes.page(pid: target) : "", added: never) else { return [] }
                let seen = Eyes.read(pid: target)
                return seen.elements.filter { !$0.secure }.map(\.name)
            } ?? []
        }
        return Vocabulary.pick(open: open, screen: screen, apps: AppFinder.shared.names)
    }

    private func click(_ p: CGPoint, _ kind: Action.Click? = nil) async throws {
        // The user's own pointer goes back to where it was.
        let home = CGEvent(source: nil)?.location
        defer { if let home { CGWarpMouseCursorPosition(home) } }
        let right = kind == .right
        let once: [(CGEventType, Int64)] = right ? [(.rightMouseDown, 1), (.rightMouseUp, 1)] : [(.leftMouseDown, 1), (.leftMouseUp, 1)]
        for (type, count) in [(CGEventType.mouseMoved, 0)] + once + (kind == .double ? [(.leftMouseDown, 2), (.leftMouseUp, 2)] : []) {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: right ? .right : .left)
            if type == .leftMouseDown || type == .rightMouseDown { pointer.press() }
            if count > 0 { e?.setIntegerValueField(.mouseEventClickState, value: count) }
            e?.flags = []
            try post(e)
            // Never leave the button down, even when stopped.
            try? await Task.sleep(for: .milliseconds(20))
        }
        try Task.checkCancellation()
    }

    private func type(_ text: String) async throws {
        var chunk = "", typed = ""
        func flush() throws {
            guard !chunk.isEmpty else { return }
            let units = Array(chunk.utf16)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                e?.flags = []
                e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                try post(e)
            }
            typed += chunk
            chunk = ""
        }
        do {
            for c in text {
                if c.isNewline {
                    try flush()
                    try press(KeyCombo("return"))
                    typed.append(c)
                } else {
                    chunk.append(c)
                    if chunk.utf16.count < 16 { continue }
                    try flush()
                }
                try await pause(8)
                try checkFront()
                try await waitForUser(typed: typed)
            }
            try flush()
        } catch let e as CommandError { throw CommandError(e.message, typed: typed) } catch is UserTookOver { throw UserTookOver(typed: typed) }
        try await pause(60)
    }

    private func press(_ combo: KeyCombo) throws {
        guard let code = Keys.code(for: combo.key) else { throw CommandError("There is no key called \(combo.key).") }
        var flags: CGEventFlags = []
        if combo.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if combo.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if combo.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if combo.modifiers.contains(.control) { flags.insert(.maskControl) }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            e?.flags = flags
            try post(e)
        }
    }

    private func scroll(_ direction: Action.Direction, _ pages: Double) async throws {
        let window = Eyes.windowFrame(pid: pid) ?? CGDisplayBounds(CGMainDisplayID())
        let tall = direction == .up || direction == .down
        let middle = CGPoint(x: window.midX, y: window.midY)
        if Eyes.owner(at: middle) == getpid() { try await letThrough(at: middle) }
        await pointer.go(to: CGPoint(x: window.midX, y: window.midY), label: "Scroll \(direction.rawValue)", style: .scrolling)
        let total = (tall ? window.height : window.width) * 0.8 * pages
        let sign: Double = direction == .up || direction == .left ? 1 : -1
        for _ in 0..<8 {
            let step = Int32(max(min(total / 8 * sign, 20_000), -20_000))
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: tall ? step : 0, wheel2: tall ? 0 : step, wheel3: 0)
            e?.location = CGPoint(x: window.midX, y: window.midY)
            try post(e)
            try await pause(16)
        }
        try await pause(120)
    }
}

/// Key names to key codes, for the keyboard layout in use.
@MainActor
enum Keys {
    private static let named: [String: Int] = [
        "return": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
        "escape": kVK_Escape, "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
    ]

    static func code(for key: String) -> CGKeyCode? {
        if let n = named[key] { return CGKeyCode(n) }
        guard key.count == 1, let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            for code in UInt16(0)..<128 {
                var dead: UInt32 = 0, length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let ok = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
                if ok == noErr, length > 0, String(utf16CodeUnits: characters, count: length).lowercased() == key { return code }
            }
            return nil
        }
    }
}

/// Lets a control cross to another thread. Accessibility allows calls from any.
struct Held: @unchecked Sendable {
    let element: AXUIElement
    init(_ e: AXUIElement) { element = e }
}

extension MacBody {
    /// The result of `work`, or nil when it takes longer. A stuck app cannot make Astro stand still.
    nonisolated static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
        let (results, out) = AsyncStream<T?>.makeStream()
        Task.detached(priority: .userInitiated) { out.yield(await work()) }
        let clock = Task.detached { try? await Task.sleep(for: .seconds(seconds)); out.yield(nil) }
        defer { clock.cancel(); out.finish() }
        for await r in results { return r }
        return nil
    }

    /// Remembers how an app looks before an action, and tells whether that changed.
    final class Watch: Sendable {
        private let pid: pid_t
        private let control: Held?
        private let before: Task<Eyes.Mark, Never>
        private let picture: Task<[UInt8]?, Never>
        private let hides: @Sendable (String) -> Bool
        private let seen = Flag()
        private final class Flag: @unchecked Sendable {
            private let lock = NSLock()
            private var early = false, open = true
            /// Counts only when it was made before the action.
            func made() { lock.withLock { if open { early = true } } }
            func close() { lock.withLock { open = false } }
            var isTrue: Bool { lock.withLock { early } }
        }

        /// Made while the pointer is on its way, so it costs no time.
        init(pid: pid_t, control: AXUIElement?, hides: @escaping @Sendable (String) -> Bool) {
            self.hides = hides
            let c = control.map(Held.init)
            self.pid = pid
            self.control = c
            before = Task.detached(priority: .userInitiated) { Eyes.mark(pid: pid, control: c?.element) }
            picture = Task.detached(priority: .userInitiated) { [seen] in
                let g = await Eyes.glance(pid: pid, hides: hides)
                if g != nil { seen.made() }
                return g
            }
        }

        /// Call right before the action. The picture is waited for only when a wrong answer could do harm.
        func ready(careful: Bool) async {
            let (before, picture) = (before, picture)
            _ = await MacBody.within(0.6) { _ = await before.value; if careful { _ = await picture.value } }
            seen.close()
        }

        /// True as soon as something changed, false when nothing did for most of a second,
        /// nil when there is no picture from before to be sure of that.
        func changed() async -> Bool? {
            let compare = seen.isTrue
            let (pid, control, before, picture, hides) = (pid, control, before, picture, hides)
            return await MacBody.within(1.2) { () -> Bool? in
                let was = await before.value
                for turn in 0..<18 {
                    if Eyes.mark(pid: pid, control: control?.element) != was { return true }
                    // Not everything that changes is told, so look as well.
                    if compare, turn % 5 == 4, let old = await picture.value, let now = await Eyes.glance(pid: pid, hides: hides), Eyes.differ(old, now) { return true }
                    try? await Task.sleep(for: .milliseconds(35))
                }
                return compare ? false : nil
            } ?? nil
        }
    }
}
