import Foundation

/// The user took the Mac over: they opened another app, or kept using the mouse or keyboard. Astro stops until they say so.
public struct UserTookOver: Error, Equatable, Sendable {
    /// Text that was typed before that. It is in the field already.
    public let typed: String
    public init(typed: String = "") { self.typed = typed }
}

/// Tells who brought another app to the front, the user or Astro.
public struct FrontWatch: Sendable {
    public enum Who: String, Codable, Sendable { case astro, user, other }
    private var home: Int32 = 0
    private var touched = Date.distantPast, began = Date.distantPast, ended = Date.distantPast
    /// The user is in another app than the one Astro works in.
    public private(set) var isTaken = false
    public private(set) var last: Who?

    public init() {}

    /// Astro works in this app from now on.
    public mutating func settle(in app: Int32) { (home, isTaken) = (app, false) }
    /// The user clicked, typed, or held Command. Scrolling switches no app.
    public mutating func userActed(at now: Date = Date()) { touched = max(touched, now) }
    public mutating func astroBegan(at now: Date = Date()) { (began, ended) = (now, .distantFuture) }
    public mutating func astroEnded(at now: Date = Date()) { ended = now }

    @discardableResult public mutating func changed(to app: Int32, at now: Date = Date()) -> Who {
        // An app can come up a moment after the step that opened it.
        let astros = began <= now && now < (ended == .distantFuture ? ended : ended.addingTimeInterval(3))
        let who: Who = now.timeIntervalSince(touched) < 1.5 && (!astros || touched > began) ? .user : astros ? .astro : .other
        last = who
        if app == home { isTaken = false } else if who == .user { isTaken = true } else if !isTaken { home = app }
        return who
    }
}
