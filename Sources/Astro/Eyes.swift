import AppKit
import ApplicationServices
import AstroCore
import ScreenCaptureKit

/// Reads the front window through macOS Accessibility, and takes its picture.
enum Eyes {
    struct Seen: @unchecked Sendable {
        var window = ""
        var frame = CGRect.zero
        var elements: [Element] = []
        var controls: [Int: AXUIElement] = [:]
        var text: [String] = []
        /// Where controls and texts are.
        var busy: [CGRect] = []
        /// What Return presses, when the window tells.
        var mainButton: String?
        /// The names in the menu bar.
        var menus: [String] = []
        /// The text the user has selected.
        var selection = ""
    }
    /// A picture and the part of the screen it shows.
    struct Shot: @unchecked Sendable {
        let image: CGImage
        let area: CGRect
        var size: CGSize { CGSize(width: image.width, height: image.height) }

        /// The picture as a JPEG, with these parts of the screen painted over.
        func covering(_ hide: [CGRect]) -> Data? {
            var final = image
            if !hide.isEmpty {
                guard let canvas = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
                canvas.draw(image, in: CGRect(origin: .zero, size: size))
                canvas.setFillColor(CGColor(gray: 0, alpha: 1))
                let x = size.width / area.width, y = size.height / area.height
                for r in hide {
                    canvas.fill(CGRect(x: (r.minX - area.minX) * x, y: size.height - (r.maxY - area.minY) * y, width: r.width * x, height: r.height * y)
                        .insetBy(dx: -2, dy: -2))
                }
                guard let covered = canvas.makeImage() else { return nil }
                final = covered
            }
            return NSBitmapImageRep(cgImage: final).representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        }
    }

    private static let roles: [String: String] = [
        "AXButton": "button", "AXLink": "link", "AXTextField": "text field", "AXTextArea": "text area", "AXSearchField": "search field",
        "AXComboBox": "combo box", "AXCheckBox": "checkbox", "AXRadioButton": "radio button", "AXPopUpButton": "pop-up menu",
        "AXMenuButton": "menu button", "AXMenuItem": "menu item", "AXSlider": "slider", "AXDisclosureTriangle": "disclosure",
        "AXTab": "tab", "AXSwitch": "switch", "AXIncrementor": "stepper", "AXCell": "cell",
    ]
    private static let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
                                kAXPlaceholderValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXFocusedAttribute,
                                kAXHelpAttribute]

    /// Reads for at most this long: a slow app must not make Astro slow.
    private static let patience = 0.7
    private static let mostControls = 220

    private static func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attribute(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static func app(_ pid: pid_t) -> AXUIElement {
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 0.4)
        return a
    }

    private static func window(_ app: AXUIElement) -> AXUIElement? { element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) }

    /// The front window, also while a sheet hangs on it.
    private static func whole(_ pid: pid_t) -> AXUIElement? {
        guard let w = window(app(pid)) else { return nil }
        return attribute(w, kAXRoleAttribute) as? String == "AXSheet" ? element(w, kAXParentAttribute) ?? w : w
    }
    static func wholeTitle(pid: pid_t) -> String { whole(pid).flatMap { attribute($0, kAXTitleAttribute) as? String } ?? "" }
    static func windowTitle(pid: pid_t) -> String { window(app(pid)).flatMap { attribute($0, kAXTitleAttribute) as? String } ?? "" }
    /// The address of the page in front, when a browser tells.
    static func page(pid: pid_t) -> String {
        guard let w = whole(pid) else { return "" }
        let end = Date().addingTimeInterval(0.25)
        if let d = attribute(w, kAXDocumentAttribute) as? String, d.contains("://") { return d }
        // Some browsers tell it only on the page itself.
        var queue = [w], next = 0
        while next < queue.count, next < 80, Date() < end {
            let e = queue[next]
            next += 1
            if attribute(e, kAXRoleAttribute) as? String == "AXWebArea" { return (attribute(e, kAXURLAttribute) as? URL)?.absoluteString ?? "" }
            queue += attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return ""
    }
    /// What a user would call a control, as in `Element.name`.
    static func name(_ e: AXUIElement) -> String { describe(e).map { $0.label.isEmpty && !$0.secure ? insideText(e) : $0.label } ?? "" }
    static func windowFrame(pid: pid_t) -> CGRect? { window(app(pid)).flatMap(describe)?.frame }
    /// Where the cursor is, for keeping it uncovered. Nothing of the field's content is read.
    static func cursorFrame(pid: pid_t) -> CGRect? {
        guard let e = element(app(pid), kAXFocusedUIElementAttribute), let role = attribute(e, kAXRoleAttribute) as? String,
              ["AXTextField", "AXTextArea", "AXComboBox"].contains(role), let p = attribute(e, kAXPositionAttribute), let s = attribute(e, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &frame.origin)
        AXValueGetValue(s as! AXValue, .cgSize, &frame.size)
        return frame.isEmpty ? nil : frame
    }
    static func hasFocus(_ e: AXUIElement) -> Bool { attribute(e, kAXFocusedAttribute) as? Bool ?? false }
    static func passwordHasFocus(pid: pid_t) -> Bool { element(app(pid), kAXFocusedUIElementAttribute).flatMap(describe)?.secure ?? false }

    /// One control in Astro's own words. The id is given later.
    static func describe(_ e: AXUIElement) -> Element? {
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, names as CFArray, AXCopyMultipleAttributeOptions(), &raw) == .success,
              let v = raw as? [AnyObject], v.count == names.count, let role = v[0] as? String else { return nil }
        func text(_ i: Int) -> String { (v[i] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        var origin = CGPoint.zero, size = CGSize.zero
        if CFGetTypeID(v[6]) == AXValueGetTypeID() { AXValueGetValue(v[6] as! AXValue, .cgPoint, &origin) }
        if CFGetTypeID(v[7]) == AXValueGetTypeID() { AXValueGetValue(v[7] as! AXValue, .cgSize, &size) }
        let secure = text(1) == "AXSecureTextField"
        let label = [text(2), text(3), text(5), text(10)].first { !$0.isEmpty } ?? ""
        var value = secure ? "" : text(4)
        if value.isEmpty, !secure, let n = v[4] as? NSNumber, ["AXCheckBox", "AXSwitch", "AXRadioButton"].contains(role) { value = n.boolValue ? "on" : "off" }
        return Element(id: 0, role: text(1) == "AXSearchField" ? "search field" : roles[role] ?? role, label: label, value: value,
                       frame: CGRect(origin: origin, size: size), enabled: v[8] as? Bool ?? true, secure: secure, focused: v[9] as? Bool ?? false)
    }

    static func read(pid: pid_t) -> Seen {
        var seen = Seen()
        let app = app(pid)
        // Browsers and Electron apps share their contents only when asked.
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where attribute(app, name) as? Bool != true {
            AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanTrue)
        }
        guard let window = window(app) else { return seen }
        seen.window = attribute(window, kAXTitleAttribute) as? String ?? ""
        seen.frame = describe(window)?.frame ?? .zero
        seen.mainButton = element(window, kAXDefaultButtonAttribute).map(name)
        let end = Date().addingTimeInterval(patience)
        seen.menus = menuBar(app).dropFirst().map(\.name)
        if let f = element(app, kAXFocusedUIElementAttribute), describe(f)?.secure == false {
            seen.selection = String((attribute(f, kAXSelectedTextAttribute) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        }
        var area = seen.frame.insetBy(dx: -40, dy: -40)
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        // An open menu hangs on the app, not on the window, and it is what the user would look at first.
        if let menu = openMenu(app) {
            queue.insert((menu, 0), at: 0)
            if !area.isEmpty, let f = describe(menu)?.frame { area = area.union(f) }
        }
        var next = 0, id = 1, letters = 0
        while next < queue.count, id <= mostControls, Date() < end {
            let (e, depth) = queue[next]
            next += 1
            if let d = describe(e) {
                let shows = d.frame.width > 1 && d.frame.height > 1 && (seen.frame.isEmpty || area.intersects(d.frame))
                // What is scrolled out of view is skipped, with everything in it.
                if depth > 0, !shows, d.frame.width > 1 { continue }
                if shows {
                    if roles.values.contains(d.role) || d.role == "AXStaticText" { seen.busy.append(d.frame) }
                    if roles.values.contains(d.role) {
                        let label = d.label.isEmpty ? insideText(e) : d.label
                        if d.role != "cell" || !label.isEmpty {
                            // The label is kept exactly as read, so it can be compared before a press.
                            seen.elements.append(Element(id: id, role: d.role, label: d.label, value: d.label.isEmpty && !d.secure && d.value.isEmpty ? label : d.value,
                                                         frame: d.frame, enabled: d.enabled, secure: d.secure, focused: d.focused))
                            seen.controls[id] = e
                            id += 1
                        }
                    } else if d.role == "AXStaticText", letters < 3000 {
                        let t = d.value.isEmpty ? d.label : d.value
                        if !t.isEmpty { seen.text.append(t); letters += t.count }
                    }
                }
            }
            guard depth < 40 else { continue }
            let children = (attribute(e, kAXVisibleChildrenAttribute) ?? attribute(e, kAXChildrenAttribute)) as? [AXUIElement] ?? []
            queue += children.prefix(200).map { ($0, depth + 1) }
        }
        return seen
    }

    // MARK: - Menus

    private static func menuBar(_ app: AXUIElement) -> [(name: String, item: AXUIElement)] {
        guard let bar = element(app, kAXMenuBarAttribute) else { return [] }
        return items(in: bar)
    }

    private static func items(in menu: AXUIElement) -> [(name: String, item: AXUIElement)] {
        (attribute(menu, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(120).compactMap { e in
            guard let t = attribute(e, kAXTitleAttribute) as? String, !t.isEmpty else { return nil }
            return (t, e)
        }
    }

    /// A menu that is open right now, such as after a right click.
    private static func openMenu(_ app: AXUIElement) -> AXUIElement? {
        var e = element(app, kAXFocusedUIElementAttribute)
        for _ in 0..<4 {
            guard let now = e, let role = attribute(now, kAXRoleAttribute) as? String else { break }
            if role == kAXMenuRole { return now }
            guard role == kAXMenuItemRole else { break }
            e = element(now, kAXParentAttribute)
        }
        return (attribute(app, kAXChildrenAttribute) as? [AXUIElement] ?? []).first { attribute($0, kAXRoleAttribute) as? String == kAXMenuRole }
    }

    /// The command at this place in the menu bar, with its real names. When there is none, the error says what there is.
    static func menuItem(pid: pid_t, path: [String]) throws -> (item: Held, names: [String]) {
        func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "").trimmingCharacters(in: .whitespaces) }
        var list = menuBar(app(pid)), names: [String] = []
        guard !list.isEmpty else { throw CommandError("This app has no menu bar that Astro can use.") }
        for (i, part) in path.enumerated() {
            let same = list.filter { plain($0.name) == plain(part) }, begins = list.filter { plain($0.name).hasPrefix(plain(part)) }
            guard let found = same.first ?? (begins.count == 1 ? begins[0] : nil) else {
                throw CommandError("There is no “\(part)” in \(names.last.map { "the menu “\($0)”" } ?? "the menu bar"). It has: \(list.prefix(45).map(\.name).joined(separator: ", ")).")
            }
            names.append(found.name)
            let inside = (attribute(found.item, kAXChildrenAttribute) as? [AXUIElement] ?? []).first.map(items) ?? []
            if i == path.count - 1 {
                guard inside.isEmpty else { throw CommandError("“\(found.name)” is a menu. It has: \(inside.prefix(45).map(\.name).joined(separator: ", ")).") }
                guard attribute(found.item, kAXEnabledAttribute) as? Bool ?? true else { throw CommandError("“\(found.name)” can't be used right now.") }
                return (Held(found.item), names)
            }
            list = inside
        }
        throw CommandError("The menu needs a command.")
    }

    // MARK: - Loading

    /// Whether the page in front says that it is still loading.
    static func isLoading(pid: pid_t) -> Bool {
        guard let w = window(app(pid)) else { return false }
        let end = Date().addingTimeInterval(0.2)
        var queue = [w], next = 0
        while next < queue.count, next < 80, Date() < end {
            let e = queue[next]
            next += 1
            if attribute(e, kAXRoleAttribute) as? String == "AXWebArea" { return attribute(e, "AXLoaded") as? Bool == false }
            queue += attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return false
    }

    /// The words inside a button or cell that has no name of its own.
    private static func insideText(_ e: AXUIElement, _ depth: Int = 0) -> String {
        guard depth < 3, let children = attribute(e, kAXChildrenAttribute) as? [AXUIElement] else { return "" }
        for c in children.prefix(4) {
            if let d = describe(c), !d.secure {
                if !d.label.isEmpty { return d.label }
                if d.role == "AXStaticText", !d.value.isEmpty { return d.value }
            }
            let deeper = insideText(c, depth + 1)
            if !deeper.isEmpty { return deeper }
        }
        return ""
    }

    /// Every question to another app gets an answer or gives up within this time. Without it,
    /// macOS waits 6 seconds, and Astro would stand still for as long.
    static func limitWaiting() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5) }

    /// The windows on screen, the front one first. Astro's windows that let clicks through are left out.
    static func panes(at p: CGPoint, except passable: Set<Int>) -> [Pane] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { w in
            guard let owner = w[kCGWindowOwnerPID] as? pid_t, let b = w[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: b),
                  frame.contains(p), !passable.contains(w[kCGWindowNumber] as? Int ?? -1) else { return nil }
            return Pane(owner: owner, app: w[kCGWindowOwnerName] as? String ?? "another app", frame: frame, alpha: w[kCGWindowAlpha] as? Double ?? 1)
        }
    }

    /// The app whose window would get a click at a spot, by the rules macOS uses for real clicks.
    /// It sees every level, also bars that float over everything, and skips windows that let clicks through.
    @MainActor static func owner(at p: CGPoint) -> pid_t? {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let n = NSWindow.windowNumber(at: NSPoint(x: p.x, y: top - p.y), belowWindowWithWindowNumber: 0)
        guard n > 0, let w = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(n)) as? [[CFString: Any]])?.first else { return nil }
        return w[kCGWindowOwnerPID] as? pid_t
    }

    /// The control that macOS finds at a spot: in one app, or in whatever is on top.
    static func hit(_ p: CGPoint, in pid: pid_t? = nil) -> AXUIElement? {
        var e: AXUIElement?
        let from = pid.map(app) ?? AXUIElementCreateSystemWide()
        return AXUIElementCopyElementAtPosition(from, Float(p.x), Float(p.y), &e) == .success ? e : nil
    }

    static func owner(of e: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(e, &pid) == .success ? pid : nil
    }

    /// Whether one of the two holds the other, or they are the same.
    static func belong(_ a: AXUIElement, _ b: AXUIElement) -> Bool {
        func climbs(_ from: AXUIElement, to: AXUIElement) -> Bool {
            var e: AXUIElement? = from
            for _ in 0..<8 {
                guard let now = e else { return false }
                if CFEqual(now, to) { return true }
                e = element(now, kAXParentAttribute)
            }
            return false
        }
        return climbs(a, to: b) || climbs(b, to: a)
    }

    static func can(_ e: AXUIElement, _ action: String) -> Bool {
        var names: CFArray?
        return AXUIElementCopyActionNames(e, &names) == .success && (names as? [String] ?? []).contains(action)
    }

    /// The nearest control around a spot that can be pressed.
    static func pressable(_ e: AXUIElement) -> AXUIElement? {
        var now: AXUIElement? = e
        for _ in 0..<4 {
            guard let c = now else { return nil }
            if can(c, kAXPressAction) { return c }
            now = element(c, kAXParentAttribute)
        }
        return nil
    }

    static func raise(pid: pid_t) { if let w = window(app(pid)) { AXUIElementPerformAction(w, kAXRaiseAction as CFString) } }

    /// The few things that tell whether an action did something. Quick to read, so it can be read often.
    struct Mark: Equatable, @unchecked Sendable {
        var front: pid_t = 0
        var windows: [Int] = []
        var title = ""
        var focus: Element?
        var control: Element?
        var selected = ""
    }

    static func mark(pid: pid_t, control: AXUIElement?) -> Mark {
        var m = Mark(front: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        m.windows = list.filter { $0[kCGWindowOwnerPID] as? pid_t == pid }.compactMap { $0[kCGWindowNumber] as? Int }.sorted()
        let a = app(pid)
        m.title = window(a).flatMap { attribute($0, kAXTitleAttribute) as? String } ?? ""
        m.focus = element(a, kAXFocusedUIElementAttribute).flatMap(describe)
        m.control = control.flatMap(describe)
        if let control { m.selected = "\(attribute(control, kAXSelectedAttribute) as? Bool ?? false) \(attribute(control, kAXExpandedAttribute) as? Bool ?? false)" }
        return m
    }

    /// The app's front window. Needs no permission.
    static func front(_ pid: pid_t) -> CGRect? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.first { $0[kCGWindowOwnerPID] as? pid_t == pid && $0[kCGWindowLayer] as? Int == 0 }
            .flatMap { $0[kCGWindowBounds] as? NSDictionary }.flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    /// A small gray picture of the app, to notice changes that Accessibility does not tell.
    static func glance(pid: pid_t, hides: @escaping @Sendable (String) -> Bool = { _ in false }) async -> [UInt8]? {
        guard Permissions.canSee, let image = await picture(pid: pid, longest: 480, hides: hides)?.image else { return nil }
        var gray = [UInt8](repeating: 0, count: image.width * image.height)
        let drawn = gray.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? gray : nil
    }

    /// More than a blinking cursor changed.
    static func differ(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return true }
        var n = 0
        for i in a.indices where abs(Int(a[i]) - Int(b[i])) > 14 { n += 1 }
        return n > 14
    }

    /// A picture of the front app, as sharp as the AI can use. Other apps are not in it, and neither are
    /// windows behind the front one that `hides` picks by name.
    static func picture(pid: pid_t, longest: Double = 1400, hides: @escaping @Sendable (String) -> Bool = { _ in false }) async -> Shot? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let app = content.applications.first(where: { $0.processID == pid }) else { return nil }
        let mine = content.windows.filter { $0.owningApplication?.processID == pid }
        // Apps that do not tell their front window still have one on top.
        let main = whole(pid).flatMap(describe)?.frame ?? front(pid) ?? .zero
        let middle = CGPoint(x: main.midX, y: main.midY)
        guard let display = content.displays.first(where: { CGDisplayBounds($0.displayID).contains(middle) }) ?? content.displays.first else { return nil }
        let screen = CGDisplayBounds(display.displayID)
        // Menus, sheets and palettes are windows of their own.
        func isMain(_ w: SCWindow) -> Bool { abs(w.frame.minX - main.minX) + abs(w.frame.minY - main.minY) + abs(w.frame.width - main.width) + abs(w.frame.height - main.height) < 8 }
        let hidden = mine.filter { w in w.windowLayer == 0 && !isMain(w) && w.title.map { !$0.isEmpty && hides($0) } == true }
        let parts = mine.filter { w in !hidden.contains(w) && w.frame.width > 20 && w.frame.height > 20 }.map(\.frame)
        let area = parts.reduce(main) { $0.isEmpty ? $1 : $0.union($1) }.intersection(screen).integral
        guard area.width > 20, area.height > 20 else { return nil }
        let scale = min(2, longest / max(area.width, area.height))
        let config = SCStreamConfiguration()
        config.sourceRect = area.offsetBy(dx: -screen.minX, dy: -screen.minY)
        config.width = Int(area.width * scale)
        config.height = Int(area.height * scale)
        config.showsCursor = false
        let filter = SCContentFilter(display: display, including: [app], exceptingWindows: hidden)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return Shot(image: image, area: area)
    }
}
