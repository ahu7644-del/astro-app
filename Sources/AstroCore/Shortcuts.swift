import Foundation

/// Requests simple enough to run at once, without asking an AI.
public struct Shortcuts: Sendable {
    /// Names of installed apps, as the user would say them.
    public let apps: [String]
    public init(apps: [String]) { self.apps = apps }

    static let politeStarts = ["hey astro", "astro", "please", "can you", "could you", "would you"]

    public static func tidy(_ text: String) -> String {
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: ".!?,"))
        var changed = true
        while changed {
            changed = false
            for p in politeStarts where t.hasPrefix(p + " ") || t.hasPrefix(p + ",") {
                t = String(t.dropFirst(p.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
                changed = true
            }
        }
        if t.hasSuffix(" please") { t = String(t.dropLast(7)) }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
    }

    public static func isStop(_ text: String) -> Bool { ["stop", "cancel", "stop it", "never mind", "nevermind"].contains(tidy(text)) }

    func app(named said: String) -> String? {
        let s = said.hasPrefix("the ") ? String(said.dropFirst(4)) : said
        let wanted = s.hasSuffix(" app") ? String(s.dropLast(4)) : s
        return AppNames.find(wanted, in: apps)
    }

    /// The whole request is one simple action.
    public func whole(_ text: String) -> Action? {
        let t = Self.tidy(text)
        switch t {
        case "scroll down": return .scroll(.down, pages: 1)
        case "scroll up": return .scroll(.up, pages: 1)
        case "new tab", "open a new tab": return .keys(KeyCombo("t", [.command]))
        case "undo", "undo that": return .keys(KeyCombo("z", [.command]))
        case "go back": return .keys(KeyCombo("[", [.command]))
        default: break
        }
        for verb in ["open ", "launch ", "start ", "switch to ", "go to "] where t.hasPrefix(verb) {
            let rest = String(t.dropFirst(verb.count))
            if let a = app(named: rest) { return .openApp(a) }
            if rest.contains("."), !rest.contains(" "), let url = Links.safe(rest) { return .openLink(url) }
        }
        return nil
    }

    /// A simple step that is certain as soon as its last word stands: "open Notes", "scroll down".
    /// It is wanted too when more follows, and it is easy to undo.
    public func certain(_ partial: String) -> Action? {
        let t = Self.tidy(partial)
        if t == "scroll down" || t == "scroll up" { return whole(partial) }
        for verb in ["open ", "launch ", "switch to "] where t.hasPrefix(verb) {
            let rest = String(t.dropFirst(verb.count))
            // "Photo" may become "Photo Booth", and "Google" may become "Google Chrome".
            guard rest.count > 2, let a = app(named: rest), !apps.contains(where: { $0 != a && $0.lowercased().hasPrefix(rest) }) else { return nil }
            return .openApp(a)
        }
        return nil
    }

    /// A safe first step that is already certain while the user still talks:
    /// "open Safari and ..." opens Safari now.
    public func early(_ partial: String) -> Action? {
        let t = Self.tidy(partial)
        for verb in ["open ", "launch ", "switch to "] where t.hasPrefix(verb) {
            let rest = String(t.dropFirst(verb.count))
            for joint in [" and ", " then ", ", "] {
                if let r = rest.range(of: joint), let a = app(named: String(rest[..<r.lowerBound])) { return .openApp(a) }
            }
        }
        return nil
    }
}

/// Picks out the words that speech recognition has settled on. The last word
/// is held back while the user talks, because it may still change.
public struct SteadyWords: Sendable {
    private var last: [Substring] = []
    private var given = 0
    public init() {}

    /// New words that are settled, with everything before them.
    public mutating func add(_ partial: String) -> String? {
        let words = partial.split(separator: " ")
        let same = zip(words, last).prefix { $0.lowercased() == $1.lowercased() }.count
        last = words
        let steady = min(same, words.count - 1)
        guard steady >= 3, steady > given else { return nil }
        given = steady
        return words.prefix(steady).joined(separator: " ")
    }

    /// The user paused, so the last word counts too.
    public mutating func pause() -> String? {
        guard last.count > given else { return nil }
        given = last.count
        return last.joined(separator: " ")
    }
}
