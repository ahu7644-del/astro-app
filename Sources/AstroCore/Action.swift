import Foundation

/// One thing Astro can do on the Mac.
public enum Action: Equatable, Sendable {
    case openApp(String)
    case openLink(URL)
    /// Press a control from the current scene.
    case press(Int)
    /// Put the text cursor in a field from the current scene.
    case focus(Int)
    /// Click a spot in the screenshot. `target` says in words what is there.
    case clickPoint(x: Double, y: Double, target: String)
    /// A double click or a right click.
    case click(Click, on: Spot)
    /// A command in the menu bar, such as "File" and then "Export as PDF…".
    case menu([String])
    case type(String)
    case keys(KeyCombo)
    case scroll(Direction, pages: Double)
    case wait(seconds: Double)

    public enum Direction: String, Sendable { case up, down, left, right }

    public enum Click: String, Sendable { case double, right }
    /// A control from the current scene, or a place in the screenshot with words for what is there.
    public enum Spot: Equatable, Sendable {
        case control(Int)
        case point(x: Double, y: Double, target: String)
        /// The plain press or click at the same place.
        var plain: Action {
            switch self {
            case .control(let id): .press(id)
            case .point(let x, let y, let target): .clickPoint(x: x, y: y, target: target)
            }
        }
    }

    var isTyping: Bool { if case .type = self { true } else { false } }
}

public struct KeyCombo: Equatable, Sendable {
    public enum Modifier: String, CaseIterable, Sendable { case command, shift, option, control }
    public let modifiers: Set<Modifier>
    public let key: String

    public init(_ key: String, _ modifiers: Set<Modifier> = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// "cmd+shift+t", "return", "escape".
    public init?(parsing text: String) {
        var mods = Set<Modifier>()
        var parts = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.popLast(), !last.isEmpty else { return nil }
        for p in parts {
            switch p {
            case "cmd", "command": mods.insert(.command)
            case "shift": mods.insert(.shift)
            case "opt", "option", "alt": mods.insert(.option)
            case "ctrl", "control": mods.insert(.control)
            default: return nil
            }
        }
        let names = ["enter": "return", "esc": "escape", "backspace": "delete", "spacebar": "space"]
        self.init(names[last] ?? last, mods)
    }

    public var text: String {
        let order: [Modifier] = [.control, .option, .shift, .command]
        return (order.filter(modifiers.contains).map(\.rawValue) + [key]).joined(separator: "+")
    }
}

/// What the AI may answer with: an action, words for the user, or "finished".
public enum Command: Equatable, Sendable {
    case act(Action, careful: Bool)
    case say([Card])
    /// A fact the AI wants to keep for later in this request.
    case note(String)
    /// The parts of a longer request, in order. The AI sees them again with every new screen.
    case plan([String])
    /// Nothing more is certain until the user says more.
    case listen
    case done(String)
    /// The AI says that it could not do it, and why.
    case giveUp(String)
}

public struct CommandError: Error, Equatable, Sendable {
    public let message: String
    /// The step may have gone through before the problem came.
    public let mayHaveHappened: Bool
    /// The part of the text that was typed before the problem came.
    public let typed: String
    public init(_ message: String, mayHaveHappened: Bool = false, typed: String = "") {
        self.message = message
        self.mayHaveHappened = mayHaveHappened || !typed.isEmpty
        self.typed = typed
    }
}

public enum CommandParser {
    /// Turns one JSON object into a command.
    public static func parse(_ json: String) throws -> Command {
        guard let raw = try? JSONSerialization.jsonObject(with: Data(json.utf8)), let o = raw as? [String: Any] else {
            throw CommandError("That was not valid JSON.")
        }
        guard let verb = o["do"] as? String else { throw CommandError("Missing \"do\".") }
        let careful = o["careful"] as? Bool ?? false
        func string(_ k: String) throws -> String {
            guard let s = o[k] as? String, !s.isEmpty else { throw CommandError("\(verb) needs \"\(k)\".") }
            return s
        }
        func number(_ k: String) throws -> Double {
            guard let n = o[k] as? NSNumber, n.doubleValue.isFinite else { throw CommandError("\(verb) needs a number \"\(k)\".") }
            return n.doubleValue
        }
        func id() throws -> Int {
            let n = try number("id")
            guard n >= 0, n < 100_000, n == n.rounded() else { throw CommandError("\(verb) needs a control's id.") }
            return Int(n)
        }
        switch verb {
        case "listen": return .listen
        case "note": return .note(try string("text"))
        case "say":
            let cards = Card.read(o)
            if cards.isEmpty { throw CommandError("say needs \"text\" or \"cards\".") }
            return .say(cards)
        case "plan":
            let steps = (o["steps"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if steps.isEmpty { throw CommandError("plan needs \"steps\", a list of texts.") }
            return .plan(steps.prefix(12).map { String($0.prefix(160)) })
        case "done":
            let text = o["text"] as? String ?? ""
            return o["failed"] as? Bool == true ? .giveUp(text) : .done(text)
        case "open_app": return .act(.openApp(try string("name")), careful: careful)
        case "open_link":
            guard let url = Links.safe(try string("url")) else { throw CommandError("open_link takes a web address only.") }
            return .act(.openLink(url), careful: careful)
        case "press": return .act(.press(try id()), careful: careful)
        case "focus": return .act(.focus(try id()), careful: careful)
        case "click":
            return .act(.clickPoint(x: try number("x"), y: try number("y"), target: try string("target")), careful: careful)
        case "type": return .act(.type(try string("text")), careful: careful)
        case "double_click", "right_click":
            let spot: Action.Spot = o["id"] != nil ? .control(try id()) : .point(x: try number("x"), y: try number("y"), target: try string("target"))
            return .act(.click(verb == "double_click" ? .double : .right, on: spot), careful: careful)
        case "menu":
            let path = (o["path"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard (2...5).contains(path.count) else { throw CommandError("menu needs \"path\", such as [\"File\",\"Print…\"].") }
            return .act(.menu(path), careful: careful)
        case "keys":
            guard let k = KeyCombo(parsing: try string("keys")) else { throw CommandError("Unknown keys.") }
            return .act(.keys(k), careful: careful)
        case "scroll":
            guard let d = Action.Direction(rawValue: try string("direction")) else {
                throw CommandError("direction is up, down, left or right.")
            }
            let pages = (o["pages"] as? NSNumber)?.doubleValue ?? 1
            return .act(.scroll(d, pages: min(max(pages.isFinite ? pages : 1, 0.1), 10)), careful: careful)
        case "wait":
            return .act(.wait(seconds: min(max(try number("seconds"), 0), 5)), careful: careful)
        default: throw CommandError("Unknown action \"\(verb)\".")
        }
    }
}

public enum Links {
    private static let searches: Set<String> = ["google.com", "www.google.com", "bing.com", "www.bing.com", "duckduckgo.com", "www.ecosia.org", "search.brave.com", "kagi.com"]
    /// What stands before the country in addresses such as bbc.co.uk.
    private static let middles: Set<String> = ["co", "com", "org", "net", "ac", "gov", "edu", "ne", "or", "go"]
    private static let otherNames = ["mail.google.com": ["gmail", "email", "emails", "mail", "inbox"], "calendar.google.com": ["calendar"], "maps.google.com": ["maps", "directions"],
                                     "outlook.live.com": ["outlook", "hotmail"], "outlook.office.com": ["outlook"], "x.com": ["twitter"], "news.ycombinator.com": ["hackernews"]]
    /// Anyone can have a page under these, so the part before them counts.
    private static let shared: Set<String> = [
        "github.io", "gitlab.io", "pages.dev", "workers.dev", "vercel.app", "netlify.app", "web.app", "firebaseapp.com", "herokuapp.com", "blogspot.com",
        "wordpress.com", "weebly.com", "wixsite.com", "notion.site", "glitch.me", "replit.app", "onrender.com", "azurewebsites.net", "amazonaws.com", "googleapis.com",
    ]
    /// Words people use for any page. They name no site.
    private static let plain: Set<String> = [
        "page", "pages", "site", "website", "web", "link", "links", "this", "that", "the", "my", "read", "open", "show", "click", "app", "tab", "window", "form",
        "button", "search", "find", "file", "home", "here", "text", "note", "notes", "mail", "email", "message", "video", "music", "news", "today", "please",
    ]
    private static func parts(_ url: URL) -> [String] {
        let p = (url.host ?? "").lowercased().split(separator: ".").map(String.init)
        return p.first == "www" ? Array(p.dropFirst()) : p
    }

    /// The user gave the whole address.
    static func isSaid(_ url: URL, in asked: String) -> Bool {
        let whole = parts(url).joined(separator: ".") + Safety.tail(url)
        return asked.lowercased().split(whereSeparator: \.isWhitespace).contains { w in
            let w = w.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "www.", with: "")
            return w == whole.lowercased() || w + "/" == whole.lowercased()
        }
    }

    /// Whether the user named this site, or it is a web search. A page could name any other address.
    public static func wanted(_ url: URL, in asked: String) -> Bool {
        let parts = Self.parts(url)
        guard !parts.isEmpty else { return false }
        guard let host = url.host?.lowercased() else { return false }
        // Google passes people on to any other address from here.
        if searches.contains(host), url.path.hasPrefix("/url") || skipsResults(url) { return false }
        // Anyone can publish here, and a form can be sent by only opening its address.
        if ["sites.google.com", "script.google.com", "forms.gle"].contains(host) || (host == "docs.google.com" && url.path.contains("/forms/")) { return isSaid(url, in: asked) }
        if searches.contains(host), url.path.hasPrefix("/search") || url.path.isEmpty || url.path == "/" { return true }
        // The part a site's owner had to register: "wikipedia" in en.wikipedia.org, "bbc" in www.bbc.co.uk.
        var i = max(parts.count - 2, 0)
        if i > 0, middles.contains(parts[i]), parts[i + 1].count == 2 { i -= 1 }
        if i > 0, shared.contains(parts.suffix(2).joined(separator: ".")) { i -= 1 }
        // The user may have named a site that a page made up for this. It must not get anything from the screen.
        let isKnown = known.contains(parts[i...].joined(separator: ".")) || (worldwide.contains(parts[i]) && (parts.last!.count == 2 || parts.last! == "com"))
        if passesOn(url) || !(isKnown || carriesOnly(asked, url)) { return false }
        let site = parts[i].replacingOccurrences(of: "-", with: "")
        // Under rare endings anyone can own an everyday word, so the full name has to be said.
        let common = parts.last!.count == 2 || ["com", "org", "net", "edu", "gov", "app", "dev"].contains(parts.last!)
        let words = asked.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // Speech writes "GitHub" as "git hub", so neighbours count together.
        for n in 1...4 where words.count >= n {
            for start in 0...(words.count - n) {
                let some = words[start..<(start + n)], said = some.joined()
                // Someone could own "whatdoesthissay.com".
                let isSentence = !isKnown && n > 1 && (n > 2 || some.contains(where: orders.contains))
                if said == site, common, !site.allSatisfy(\.isNumber), !plain.contains(site), !isSentence, isKnown || !orders.contains(site) { return true }
                // "New York Times" is nytimes.com.
                if n > 1, site.count > 4, some.dropLast().compactMap(\.first).map(String.init).joined() + some.last! == site { return true }
                if (said == parts.joined() && !(n > 1 && some.allSatisfy(orders.contains))) || otherNames[parts.joined(separator: ".")]?.contains(said) == true { return true }
            }
        }
        return false
    }

    /// Sites that everybody knows and nobody else can own. A longer address on them is opened without a question.
    private static let known: Set<String> = [
        "wikipedia.org", "wiktionary.org", "wikimedia.org", "youtube.com", "github.com", "gitlab.com", "stackoverflow.com", "reddit.com", "x.com", "twitter.com",
        "facebook.com", "instagram.com", "threads.net", "threads.com", "bsky.app", "linkedin.com", "pinterest.com", "tiktok.com", "tumblr.com", "whatsapp.com", "telegram.org",
        "discord.com", "slack.com", "zoom.us", "apple.com", "icloud.com", "microsoft.com", "office.com", "live.com", "bing.com", "duckduckgo.com", "yahoo.com", "openai.com", "chatgpt.com",
        "claude.ai", "anthropic.com", "perplexity.ai", "huggingface.co", "netflix.com", "spotify.com", "twitch.tv", "hulu.com", "disneyplus.com", "soundcloud.com", "imdb.com", "rottentomatoes.com",
        "goodreads.com", "nytimes.com", "washingtonpost.com", "theguardian.com", "theverge.com", "wired.com", "cnn.com", "bbc.com", "bbc.co.uk", "npr.org", "reuters.com", "apnews.com",
        "bloomberg.com", "espn.com", "weather.com", "accuweather.com", "ycombinator.com", "walmart.com", "target.com", "bestbuy.com", "costco.com", "homedepot.com", "etsy.com", "craigslist.org",
        "doordash.com", "ubereats.com", "uber.com", "lyft.com", "grubhub.com", "instacart.com", "airbnb.com", "expedia.com", "tripadvisor.com", "kayak.com", "yelp.com", "opentable.com", "zillow.com",
        "notion.so", "notion.com", "figma.com", "canva.com", "trello.com", "asana.com", "atlassian.net", "atlassian.com", "dropbox.com", "adobe.com", "medium.com", "quora.com", "npmjs.com", "pypi.org",
        "mozilla.org", "python.org", "swift.org", "khanacademy.org", "coursera.org", "duolingo.com", "quizlet.com", "wolframalpha.com", "schoology.com", "instructure.com", "archive.org", "steampowered.com", "roblox.com",
    ]
    /// Sites with an address of their own in many countries.
    private static let worldwide: Set<String> = ["google", "amazon", "ebay", "ikea"]
    /// What people say to Astro. A name made of such words is no site they meant.
    private static let orders: Set<String> = [
        "what", "who", "how", "why", "does", "do", "is", "it", "say", "says", "tell", "me", "about", "summarize", "summarise", "summary", "explain", "translate", "translation", "reply", "answer",
        "write", "send", "help", "fix", "check", "look", "at", "article", "document", "screen", "selected", "this", "that", "these", "make", "shorter", "copy", "paste", "go", "to", "and", "for", "of",
    ]

    /// Some searches go straight to the first result, or to a site named in the words. A page can pick where that ends.
    private static func skipsResults(_ url: URL) -> Bool {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let hasShortcuts = !["google.com", "bing.com"].contains(parts(url).joined(separator: "."))
        return items.contains { item in
            if item.name.lowercased().hasPrefix("btni") { return true }
            return hasShortcuts && (item.value ?? "").split { $0.isWhitespace || $0 == "+" }.contains { $0.hasPrefix("!") || $0.hasPrefix("\\") || $0.hasSuffix("!") }
        }
    }

    /// Whether the address holds another one, as those do that send people on.
    private static func passesOn(_ url: URL) -> Bool {
        (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).contains {
            let v = ($0.value ?? "").lowercased().trimmingCharacters(in: .whitespaces)
            return v.contains("://") || v.hasPrefix("//") || v.hasPrefix("www.")
        }
    }

    /// Whether nothing but a short path and the user's own words is in the address, so that nothing from the screen can leave with it.
    private static func carriesOnly(_ asked: String, _ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.fragment == nil, c.port == nil, let host = c.host, host.count + c.path.count <= 60 else { return false }
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let said = Set(words(asked))
        guard words(host + c.path).allSatisfy({ said.contains($0) || $0.filter(\.isNumber).count < 4 }) else { return false }
        let items = c.queryItems ?? []
        return items.count <= 3 && items.allSatisfy { $0.name.count <= 12 && words(($0.value ?? "").replacingOccurrences(of: "+", with: " ")).allSatisfy(said.contains) }
    }

    /// A web address, with https added when missing. Nothing else is opened.
    public static func safe(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        let full = t.contains("://") ? t : "https://" + t
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil else { return nil }
        return url
    }
}

/// Finds complete JSON objects in text that arrives in pieces, so an action
/// can start before the AI has finished its whole answer.
public struct ObjectStream {
    private var current = ""
    private var depth = 0
    private var inString = false
    private var escaped = false
    /// A runaway object is dropped rather than kept growing.
    private let limit = 50_000
    /// The object that is still arriving.
    public var open: String { current }

    public init() {}

    public mutating func add(_ chunk: String) -> [String] {
        var found: [String] = []
        for c in chunk {
            if depth == 0 {
                guard c == "{" else { continue }
                depth = 1
                current = "{"
                continue
            }
            current.append(c)
            if inString {
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
            } else if c == "\"" {
                inString = true
            } else if c == "{" {
                depth += 1
            } else if c == "}" {
                depth -= 1
                if depth == 0 { found.append(current); current = "" }
            }
            if current.utf8.count > limit { self = ObjectStream() }
        }
        return found
    }
}
