import CoreGraphics
import Foundation

/// What came of an action.
public struct Effect: Equatable, Sendable {
    /// How it was done, such as "pressed directly" or "clicked".
    public var how: String
    /// Whether something on screen changed. Nil when that says nothing.
    public var changed: Bool?
    public init(_ how: String = "", changed: Bool? = nil) {
        self.how = how
        self.changed = changed
    }
}

/// A window on the screen, as the window server lists it.
public struct Pane: Equatable, Sendable {
    public let owner: Int32
    public let app: String
    public let frame: CGRect
    public let alpha: Double
    public init(owner: Int32, app: String, frame: CGRect, alpha: Double = 1) {
        self.owner = owner
        self.app = app
        self.frame = frame
        self.alpha = alpha
    }
}

/// Decides whether a click at a spot reaches the app it is meant for.
public enum Clicks {
    public enum Top: Equatable, Sendable {
        case clear
        /// Astro's own bar or window is in the way.
        case astro
        case other(String)
    }

    /// `panes` has the front window first, without windows of Astro that let clicks through.
    /// `hit` is the app that macOS itself finds at the spot. It knows windows that let clicks through, so it decides.
    public static func top(at p: CGPoint, target: Int32, own: Int32, panes: [Pane], hit: Int32?) -> Top {
        func name(_ pid: Int32) -> String { panes.first { $0.owner == pid }?.app ?? "another app" }
        if let hit {
            return hit == target ? .clear : hit == own ? .astro : .other(name(hit))
        }
        guard let first = panes.first(where: { $0.alpha > 0.05 && $0.frame.contains(p) }) else { return .clear }
        return first.owner == target ? .clear : first.owner == own ? .astro : .other(first.app)
    }
}
