import CoreGraphics
import Foundation

/// A control Astro can see in the front window.
public struct Element: Equatable, Sendable {
    public let id: Int
    public let role: String
    public let label: String
    public let value: String
    public let frame: CGRect
    public let enabled: Bool
    public let secure: Bool
    public let focused: Bool

    /// What a user would call it. Many buttons on web pages carry their name inside, which is read as their value.
    public var name: String { label.isEmpty && Self.buttons.contains(role) ? value : label }
    /// Something to press that does not say what it does.
    public var isNameless: Bool { Self.buttons.contains(role) && name.isEmpty }
    static let buttons: Set<String> = ["button", "link", "menu item", "menu button", "tab", "cell"]

    public init(id: Int, role: String, label: String, value: String = "", frame: CGRect = .zero,
                enabled: Bool = true, secure: Bool = false, focused: Bool = false) {
        self.id = id
        self.role = role
        self.label = label
        self.value = value
        self.frame = frame
        self.enabled = enabled
        self.secure = secure
        self.focused = focused
    }
}

/// What is on screen at one moment.
public struct Scene: Sendable {
    public var app: String
    public var bundleID: String
    public var window: String
    public var elements: [Element]
    public var text: [String]
    public var image: Data?
    /// Size of `image` in pixels, and the part of the screen it shows in points.
    public var imageSize: CGSize
    public var screen: CGRect
    /// The user never wants Astro to look here, so nothing else is known about it.
    public var isPrivate = false
    /// Auto mode left out a question about the next step here.
    public var wasNotAsked = false
    /// Who brought this app to the front, when it was not there at the look before.
    public var broughtBy: FrontWatch.Who?
    /// The cursor went somewhere since this was seen, and nobody knows where.
    public private(set) var cursorIsLost = false
    /// A step since this was seen can have taken the cursor out of its field, without saying where to.
    public private(set) var cursorMayHaveMoved = false
    /// Astro just put the cursor in a browser's address field with the keyboard.
    public private(set) var cursorIsInAddress = false
    /// What Astro typed since the cursor last moved. An address can come in pieces.
    public private(set) var justTyped = ""
    /// The button Return presses, when the window tells.
    public var mainButton: String?
    /// The names in the menu bar.
    public var menus: [String] = []
    /// The text the user has selected. "This" often means it.
    public var selection = ""
    /// Where the user's own mouse is on the screen.
    public var mouse: CGPoint?
    /// Where controls and texts are, for notes that look for an empty spot.
    public var busy: [CGRect] = []

    public init(app: String, bundleID: String = "", window: String = "", elements: [Element] = [], text: [String] = [],
                image: Data? = nil, imageSize: CGSize = .zero, screen: CGRect = .zero) {
        self.app = app
        self.bundleID = bundleID
        self.window = window
        self.elements = elements
        self.text = text
        self.image = image
        self.imageSize = imageSize
        self.screen = screen
    }

    public func element(_ id: Int) -> Element? { elements.first { $0.id == id } }
    public var focused: Element? { elements.first(where: \.focused) }

    /// Keeps track of the cursor when Astro moved it, until the next look.
    /// Without being `sure` that the cursor arrived, it counts as lost.
    public mutating func follow(_ action: Action, sure: Bool = true) {
        if case .type(let t) = action { justTyped += t } else { justTyped = "" }
        noteMove(action, sure: sure)
        switch action {
        case .click(.double, on: let spot): follow(spot.plain, sure: sure)
        case .press(let id) where element(id).map(Safety.isText) == true: follow(.focus(id), sure: sure)
        case .clickPoint(let x, let y, _):
            if let p = screenPoint(x: x, y: y), let e = element(at: p), Safety.isText(e) { follow(.focus(e.id), sure: sure) }
        case .focus(let id):
            cursorIsLost = !sure
            cursorIsInAddress = false
            elements = elements.map {
                Element(id: $0.id, role: $0.role, label: $0.label, value: $0.value, frame: $0.frame, enabled: $0.enabled, secure: $0.secure, focused: sure && $0.id == id)
            }
        case .keys(let k) where k.key == "tab": (cursorIsLost, cursorIsInAddress) = (true, false)
        case .keys(let k) where k.modifiers == [.command] && ["l", "t", "n"].contains(k.key): cursorIsInAddress = Privacy.isBrowser(bundleID)
        default: break
        }
    }

    /// Looking again costs little, so anything that might move the cursor counts.
    private mutating func noteMove(_ action: Action, sure: Bool) {
        // Here Return and the arrows stay in the text.
        let inText = !cursorMayHaveMoved && focused.map { $0.role == "text area" && !Safety.isSearch($0) } == true
        switch action {
        case .scroll, .wait: break
        case .focus: cursorMayHaveMoved = !sure
        case .type(let t): if t.contains("\t") || t.contains(where: \.isNewline) && !inText { cursorMayHaveMoved = true }
        case .keys(let k):
            let command = k.modifiers.contains(.command) || k.modifiers.contains(.control)
            if command {
                // A new address or a new window puts the cursor where the next look finds it.
                if k.modifiers == [.command], ["l", "t"].contains(k.key), Privacy.isBrowser(bundleID) { cursorMayHaveMoved = false }
                // With Shift the arrows select, and the cursor stays in its text.
                else if k.modifiers == [.command, .shift], ["left", "right", "up", "down"].contains(k.key), focused.map(Safety.isText) == true { break }
                else if k.modifiers != [.command] || !["a", "c", "v", "x", "z", "b", "i", "u", "delete", "left", "right", "up", "down"].contains(k.key) { cursorMayHaveMoved = true }
            } else if ["tab", "escape"].contains(k.key) || ["return", "up", "down", "pageup", "pagedown"].contains(k.key) && !inText {
                cursorMayHaveMoved = true
            }
        // Pressing or clicking a field ends up in `.focus` again.
        case .press, .clickPoint, .openApp, .openLink, .menu: cursorMayHaveMoved = true
        case .click: break
        }
    }

    /// A spot in the screenshot as a point on the screen.
    public func screenPoint(x: Double, y: Double) -> CGPoint? {
        guard imageSize.width > 0, imageSize.height > 0, x >= 0, y >= 0, x <= imageSize.width, y <= imageSize.height else { return nil }
        return CGPoint(x: screen.minX + x / imageSize.width * screen.width, y: screen.minY + y / imageSize.height * screen.height)
    }

    /// A point on the screen as a spot in the screenshot.
    func pictureSpot(_ p: CGPoint) -> String? {
        guard imageSize.width > 0, screen.width > 0, screen.height > 0, screen.contains(p) else { return nil }
        return "\(Int((p.x - screen.minX) / screen.width * imageSize.width)),\(Int((p.y - screen.minY) / screen.height * imageSize.height))"
    }

    /// The control an action is about.
    func target(of action: Action) -> Element? {
        switch action {
        case .press(let id), .focus(let id): element(id)
        case .click(_, on: let spot): target(of: spot.plain)
        case .clickPoint(let x, let y, _): screenPoint(x: x, y: y).flatMap { element(at: $0) }
        default: nil
        }
    }

    /// The smallest control under a point.
    public func element(at p: CGPoint) -> Element? {
        elements.filter { $0.frame.contains(p) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// The scene in words for the AI. Values of password fields never appear.
    public var summary: String {
        func short(_ s: String, _ n: Int) -> String {
            let one = s.oneLine
            return one.count > n ? String(one.prefix(n)) + "…" : one
        }
        if isPrivate { return "App: \(short(app, 80))\nThe user does not let you look at or act in this app or page. Open another one, or tell them with done." }
        var lines = ["App: \(short(app, 80))", "Window: \(short(window, 120))"]
        if imageSize.width > 0 { lines.append("Screenshot: \(Int(imageSize.width))x\(Int(imageSize.height)) pixels") } else { lines.append("There is no picture of the screen. You know only what is written here, so do not use click.") }
        if !menus.isEmpty { lines.append("Menu bar: " + menus.map { short($0, 40) }.joined(separator: ", ")) }
        if let mouse, let spot = pictureSpot(mouse) {
            lines.append("The user's mouse: @\(spot)" + (element(at: mouse).map { ", over [\($0.id)]" } ?? ""))
        }
        if !selection.isEmpty { lines.append("Selected text: \"\(short(selection, 3000))\"") }
        lines.append("Controls:")
        for e in elements {
            var line = "[\(e.id)] \(e.role) \"\(short(e.label, 80))\""
            // The text being worked on is given in full, as far as it makes sense.
            let long = e.focused && Safety.isText(e) ? 2500 : 80
            if e.secure { line += " (password field, off limits)" } else if !e.value.isEmpty { line += " = \"\(short(e.value, long))\"" }
            if !e.enabled { line += " (disabled)" }
            if e.focused { line += " (has the cursor)" }
            if !e.frame.isEmpty, let spot = pictureSpot(CGPoint(x: e.frame.midX, y: e.frame.midY)) { line += " @\(spot)" }
            lines.append(line)
        }
        if elements.isEmpty { lines.append(imageSize.width > 0 ? "(none readable, use the screenshot)" : "(none readable)") }
        if !text.isEmpty { lines.append("Text on screen: " + text.map { short($0, 160) }.joined(separator: " | ")) }
        return lines.joined(separator: "\n")
    }
}
