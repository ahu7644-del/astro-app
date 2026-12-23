import CoreGraphics
import Foundation

/// Decides in code, not by asking the AI, what may run by itself.
public enum Safety {
    public enum Verdict: Equatable, Sendable {
        case go
        /// Needs the user's yes. The text says what is about to happen.
        case ask(String)
        case never(String)
        /// Nobody knows yet what this would do. Look at the screen first.
        case look
    }

    static let riskyWords: Set<String> = [
        "send", "reply", "post", "repost", "publish", "tweet", "retweet", "bid", "share", "submit", "buy", "purchase", "pay", "order", "checkout", "subscribe",
        "donate", "transfer", "delete", "remove", "erase", "trash", "discard", "unsubscribe", "uninstall", "reset", "format",
        "confirm", "agree", "accept", "allow", "authorize", "approve", "install", "sign", "logout", "book", "rent", "withdraw",
    ]
    static let messagingApps: Set<String> = [
        "com.apple.mail", "com.apple.mobilesms", "com.tinyspeck.slackmacgap", "com.hnc.discord", "net.whatsapp.whatsapp",
        "ru.keepcoder.telegram", "com.microsoft.teams2", "com.microsoft.outlook", "org.whispersystems.signal-desktop",
    ]
    static let terminals: Set<String> = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "org.alacritty", "com.github.wez.wezterm",
    ]
    static let sensitiveWindowWords: Set<String> = ["gmail", "inbox", "compose", "checkout", "payment", "billing", "outlook", "messenger"]

    static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    /// Sends, buys, deletes, shares and the like. A name in letters Astro has no words for may do any of it.
    public static func isRisky(_ label: String) -> Bool {
        if !words(label).isDisjoint(with: riskyWords) || label.lowercased().contains("log out") { return true }
        let plain = RiskyWords.plain(label)
        return !words(plain).isDisjoint(with: riskyWords) || RiskyWords.isUnreadable(plain) || !riskyParts(plain).isEmpty
    }
    /// Buttons that throw work away. Only the whole name counts, since "Clear Search" and "Replace Font" are harmless.
    static func losesWork(_ label: String) -> Bool {
        let whole = label.lowercased().filter { $0 != "’" && $0 != "'" }.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        return ["replace", "replace all", "overwrite", "dont save", "close without saving", "revert", "revert changes", "revert to saved", "clear all", "clear history", "clear data",
                "empty bin", "move to bin"].contains(whole)
    }
    private static func fillsIn(_ name: String) -> Bool {
        let raw = name.lowercased().filter(\.isLetter), n = raw.folding(options: .diacriticInsensitive, locale: nil)
        return ["autofill", "ausfullen", "remplissage", "remplir", "autorrellen", "autocompletar", "compilaautomaticamente", "compilamodulo", "riempimento", "inserimentoautomatico", "preenchimento", "preencher",
                "invullen", "vulformulier", "vulautomatischin", "autofyll", "autoutfyll", "autoudfyld", "autouzupe", "otomatikdoldur", "automatickyvyplni", "автозаполн", "заполнитьпароль", "automaattinentaytto", "automatikuskitoltes", "αυτοματησυμπληρωση"].contains { n.contains($0) }
            || ["автозаполн", "自動入力", "自动填充", "自動填寫", "자동완성", "자동채우기", "パスワードを入力", "填充密码", "填充密碼"].contains { raw.contains($0) } || raw == "fill"
    }
    /// Say what an address does wherever they stand in it.
    private static let plainActs: Set<String> = ["unsubscribe", "unsub", "logout", "logoff", "signout", "signoff", "optout", "optin", "deactivate", "rsvp", "buynow"]
    private static let linkActs = riskyWords.union(["opt", "vote", "yes", "cancel", "verify", "activate", "invite", "join", "follow", "unfollow", "like", "decline", "reject", "close", "block", "apply", "upgrade", "renew", "register", "clear", "empty"])
    /// "delete-my-account" does it, "buy-or-rent" is an article.
    private static let linkObjects: Set<String> = ["my", "me", "all", "account", "subscription", "subscriptions", "email", "emails", "address", "order", "booking", "membership", "list", "it", "this", "now", "message", "messages", "payment"]
    /// An address whose name says that it does something, such as /unsubscribe, /delete-my-account or ?action=delete, and not an article about it.
    static func doesSomething(_ url: URL) -> Bool {
        func row(_ part: String) -> [String] {
            // "deleteAccount.php"
            (part.split(separator: ".").first.map(String.init) ?? "").replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
                .lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let path = (url.path + "/" + (url.fragment ?? "")).split(separator: "/").map { row(String($0)) }.filter { !$0.isEmpty }
        if (path + (url.host ?? "").split(separator: ".").map { row(String($0)) }).contains(where: { !["how", "what", "why", "when", "where"].contains($0[0]) && !plainActs.isDisjoint(with: $0) }) { return true }
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            let name = row(item.name), value = row(item.value ?? "")
            // "?delete=1", but not "?order=newest"
            if name.count == 1, linkActs.contains(name[0]) || plainActs.contains(name[0]), ["", "1", "true", "yes"].contains(item.value ?? "") { return true }
            if ["action", "act", "do", "op", "cmd", "command", "method"].contains(name.last), !linkActs.union(plainActs).isDisjoint(with: value) { return true }
        }
        for (i, r) in path.enumerated() {
            if path[..<i].contains(where: { ["wiki", "blog", "news", "article", "articles", "docs", "help", "faq", "questions"].contains($0.joined()) }) { continue }
            if r.count > 2 {
                if linkActs.contains(r[0]), !linkObjects.isDisjoint(with: r.dropFirst()) { return true }
                continue
            }
            // "/post/123", "/vote-results", "/sign-in"
            if i + 1 < path.count, ["post", "order", "book"].contains(r.joined()) { continue }
            if r.count == 2, ["in", "key", "button", "results", "history", "status", "guide", "policy", "tips", "reviews", "number"].contains(r[1]) { continue }
            if !linkActs.isDisjoint(with: r) || r == ["log", "out"] || isRisky(r.joined(separator: " ")) { return true }
        }
        return false
    }
    /// The address that Return opens.
    private static func entered(_ action: Action, _ scene: Scene) -> URL? {
        guard case .keys(let k) = action, k.key == "return", Privacy.isBrowser(scene.bundleID) else { return nil }
        let field = scene.focused.flatMap { isText($0) && mayTakeAddress($0) ? $0.value : nil }
        guard scene.cursorIsInAddress || field != nil else { return nil }
        return Links.safe([field ?? "", scene.justTyped].max { $0.count < $1.count }!.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    private static func namesPasswords(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("password") || n.range(of: Secrets.foreign, options: [.regularExpression, .caseInsensitive]) != nil || n.range(of: Secrets.joined, options: .regularExpression) != nil
    }
    /// "Move to" > "Bin".
    private static let bins: Set<String> = ["bin", "papierkorb", "corbeille", "papelera", "cestino", "lixo", "lixeira", "prullenmand", "prullenbak"]
    static func riskyParts(_ label: String) -> [String] {
        let whole = RiskyWords.plain(label).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        return RiskyWords.alone.contains(whole) ? [whole] : RiskyWords.found(label, RiskyWords.spaced, RiskyWords.joined)
    }

    /// What to call a click on a button that says nothing about itself, so that it gets its question.
    public static let namelessButton = "a button without a name"

    /// `chain` is what macOS finds at a spot and around it, the deepest first, up to the first thing that can be pressed.
    /// A picture inside a button has no name itself. This gives the name of the button when it needs a yes.
    public static func buttonAt(_ chain: [Element]) -> String? {
        for e in chain {
            if isText(e) { return nil }
            // Rows, cards and pages hold any words. Only what is meant as a button counts with a long name.
            let button = ["button", "menu button", "menu item"].contains(e.role)
            if button || e.name.split(whereSeparator: \.isWhitespace).count <= 2, isRisky(e.name) || losesWork(e.name) { return e.name }
        }
        guard let last = chain.last, ["button", "menu button"].contains(last.role), chain.allSatisfy({ $0.name.isEmpty && $0.value.isEmpty }) else { return nil }
        return namelessButton
    }

    /// `asked` holds the user's own words. Without them, any web address passes the link check.
    /// In `auto` mode the smaller questions are left out. What sends, buys, deletes or shares is still asked about.
    public static func check(_ action: Action, in scene: Scene, careful: Bool = false, asked: String? = nil, auto: Bool = false) -> Verdict {
        if scene.isPrivate {
            switch action {
            case .openApp, .openLink, .wait: break
            default: return .never("\(scene.app) is on your “never look” list.")
            }
        }
        var verdict = rule(action, scene)
        // An address the user gave in full may hold long numbers.
        if case .openLink(let url) = action, case .ask = verdict, let asked, Links.isSaid(url, in: asked) { verdict = .go }
        if case .go = verdict, let asked, let url = addresses(action, scene).first(where: { !Links.wanted($0, in: asked) }) {
            verdict = .ask("Open \(url.host ?? "a page"), which you did not name")
        }
        if case .go = verdict, let asked, let url = (addresses(action, scene) + [entered(action, scene)].compactMap { $0 }).first(where: { doesSomething($0) && !Links.isSaid($0, in: asked) }) {
            verdict = .ask("Open \(url.host ?? "a page")\(tail(url).prefix(60)), which may do more than show a page")
        }
        let sends = sendsInWebChat(action, scene)
        // Where the cursor is now decides, so look before asking.
        if case .go = verdict, sends { return scene.cursorMayHaveMoved ? .look : .ask(sendQuestion(action, scene)) }
        if careful, case .go = verdict { return .ask(describe(action, in: scene)) }
        guard auto, !careful, case .ask = verdict else { return verdict }
        if !sends, isSmall(action, scene, asked) { return .go }
        // The typing was not asked about, so the question has to show what would run.
        if isTerminal(scene), case .keys(let k) = action, k.key == "return", !scene.justTyped.isEmpty {
            return .ask("Run “\(scene.justTyped.count > 200 ? scene.justTyped.prefix(100) + " … " + scene.justTyped.suffix(100) : scene.justTyped[...])” in \(scene.app)")
        }
        return verdict
    }

    /// Asked about by default, but nothing is sent, bought, deleted or shared by it. When in doubt it is not small.
    private static func isSmall(_ action: Action, _ scene: Scene, _ asked: String?) -> Bool {
        switch action {
        case .openLink(let url): return isPlain(url) && !doesSomething(url)
        case .press, .clickPoint:
            guard let e = scene.target(of: action), e.isNameless, !e.secure else { return false }
            if case .clickPoint(_, _, let target) = action, isRisky(target) || losesWork(target) { return false }
            // Next to a message, a sign-in or a form that is being filled in, such a button may well send it.
            let writing = !scene.justTyped.isEmpty || scene.elements.contains { isText($0) && !$0.value.isEmpty && !isSearch($0) }
            return !isSending(scene) && !writing && !scene.elements.contains(where: \.secure)
        case .type(let text):
            // It only stands there until Return, which is asked about. A single letter can answer a question at once, and so can "yy" or "11".
            if isTerminal(scene) { return Set(text).count > 1 && !answersAtOnce(text) && !text.unicodeScalars.contains { $0.properties.generalCategory == .control || $0.properties.generalCategory == .lineSeparator || $0.properties.generalCategory == .paragraphSeparator } }
            guard case .go = rule(action, scene), let asked else { return false }
            return addresses(action, scene).allSatisfy { (Links.wanted($0, in: asked) || isPlain($0)) && (!doesSomething($0) || Links.isSaid($0, in: asked)) }
        case .keys(let k): return isTerminal(scene) && k.modifiers.isEmpty && ["left", "right", "up", "down"].contains(k.key)
        default: return false
        }
    }

    private static let shortAnswers: Set<String> = ["y", "n", "a", "q", "j", "o", "s", "yep", "yeah", "yup", "no", "nope", "ok", "okay", "sure", "all", "quit", "continue", "proceed", "ja", "nein", "si", "sí", "oui", "non", "da", "sim", "да", "нет", "はい", "是"]
    /// Only when nothing else is typed: "go" answers a question, "go build" is a command.
    private static let loneAnswers: Set<String> = ["yea", "yas", "ya", "yh", "yo", "aye", "kk", "true", "go", "delete", "remove", "force", "overwrite", "replace", "accept", "agree", "confirm", "allow", "trust", "install",
        "abort", "skip", "retry", "exit", "nah", "please", "doit", "full", "affirmative", "jawohl", "vale", "tak", "ano", "evet", "igen", "好", "好的", "예", "네"]
    /// "y ", "yn" or "11": a program that waits for one key takes the first one.
    private static func answersAtOnce(_ text: String) -> Bool {
        let plain = text.lowercased().applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text.lowercased()
        guard let word = plain.split(whereSeparator: { !$0.isLetter }).first.map(String.init) else { return true }
        // "yess", "yyes"
        return shortAnswers.contains(word) || loneAnswers.contains(plain.filter(\.isLetter)) || word.allSatisfy("yes".contains) || plain.allSatisfy { !$0.isLetter || "ynaq".contains($0) }
    }

    /// Only the address of a page, with no room for something that was read on the screen.
    private static func isPlain(_ url: URL) -> Bool {
        guard let host = url.host, url.query == nil, url.fragment == nil, url.port == nil, !carriesData(url) else { return false }
        return host.count <= 40 && host.split(separator: ".").last?.contains(where: \.isLetter) == true && tail(url).count <= 40
            && (host + tail(url)).range(of: #"\d{4,}"#, options: .regularExpression) == nil
    }

    /// Code editors have a terminal of their own, which names itself: "Terminal 1, zsh".
    private static func isTerminal(_ scene: Scene) -> Bool {
        terminals.contains(scene.bundleID.lowercased()) || scene.focused.map { isText($0) && words($0.label).contains("terminal") } ?? false
    }
    /// Whether this step sends the message that is being written.
    static func sends(_ action: Action, in scene: Scene) -> Bool {
        guard isSending(scene), !isSearch(scene.focused) else { return false }
        switch action {
        case .type(let t): return t.last?.isNewline == true
        case .keys(let k): return k.key == "return" || (k.modifiers == [.command, .shift] && k.key == "d")
        case .press(let id): return scene.element(id).map { isRisky($0.name) } ?? false
        case .clickPoint(_, _, let target): return isRisky(target)
        case .menu(let path): return path.last.map(isRisky) ?? false
        default: return false
        }
    }

    static func isSending(_ scene: Scene) -> Bool {
        messagingApps.contains(scene.bundleID.lowercased()) || !words(scene.window).isDisjoint(with: sensitiveWindowWords)
            || !RiskyWords.found(scene.window, RiskyWords.windowsSpaced, RiskyWords.windowsJoined).isEmpty
    }

    /// Chats that run in a browser, as the page calls itself at the end of the window's name.
    private static let chatPages: Set<String> = [
        "whatsapp", "whatsapp web", "whatsapp business", "slack", "discord", "telegram", "telegram web", "microsoft teams", "messenger", "messages", "messages for web", "google messages for web",
        "messaging", "chat", "chats", "google chat", "wechat", "viber", "skype", "signal", "mattermost", "rocket.chat",
    ]
    private static let browserNames: Set<String> = ["google chrome", "google chrome beta", "google chrome canary", "chromium", "microsoft edge", "brave", "opera", "vivaldi", "arc", "firefox", "mozilla firefox"]

    /// The names a page gives itself. "(2) general - Acme - Slack - Google Chrome - Work" is general, acme and slack.
    static func pageParts(_ window: String) -> [String] {
        let marks = CharacterSet.alphanumerics.inverted
        var parts = RiskyWords.plain(window).replacingOccurrences(of: #"\(\d+\+?\)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+[-–—·•:]\s+|\s*\|\s*"#, with: "\n", options: .regularExpression)
            .split(separator: "\n").map { $0.trimmingCharacters(in: marks) }.filter { !$0.isEmpty }
        // The last one, because a chat can be called "Google Chrome" too.
        if let i = parts.lastIndex(where: browserNames.contains), i > 0 { parts.removeSubrange(i...) }
        // Chrome also tells what a tab is doing.
        while parts.count > 1, let last = parts.last, ["audio ", "high memory usage", "camera ", "microphone "].contains(where: last.hasPrefix) || last.range(of: #"^[\d.,]+ [mg]b$"#, options: .regularExpression) != nil { parts.removeLast() }
        return parts
    }

    /// Return sends here: in a chat on a web page, or in a field for messages or comments on any other page.
    private static func sendsInWebChat(_ action: Action, _ scene: Scene) -> Bool {
        guard Privacy.isBrowser(scene.bundleID) else { return false }
        /// "Sam", Return, "hello", Return: the first one leads from the search to the chat.
        var leaves = false
        switch action {
        case .keys(let k): guard k.key == "return", k.modifiers.isDisjoint(with: [.shift, .option]) else { return false }
        case .type(let t):
            guard t.contains(where: \.isNewline) else { return false }
            leaves = t.dropLast().contains(where: \.isNewline) && (scene.cursorIsInAddress || scene.focused.map { $0.role != "text area" || searches($0) } ?? true)
        default: return false
        }
        if !leaves, scene.cursorIsInAddress, !scene.cursorMayHaveMoved { return false }
        let field = leaves || scene.cursorIsLost || scene.cursorMayHaveMoved ? nil : scene.focused
        if let field, !isText(field) || searches(field) { return false }
        let parts = pageParts(scene.window)
        // "Discord | #general | Friends" and "Element | Family" have their name first.
        if parts.last.map(chatPages.contains) == true || RiskyWords.plain(scene.window).range(of: #"^\W*(\(\d+\+?\)\s*)?(discord|element)( \[\d+\])? \|"#, options: .regularExpression) != nil {
            // A group gets its name in a chat too.
            return field.map { takesMessages($0.label) || !mayTakeAddress($0) && ($0.role == "text area" || words($0.label).isDisjoint(with: ["name", "title"])) } ?? true
        }
        let social = parts.last.map { ["instagram", "facebook", "tiktok"].contains($0) } == true || [" on instagram", " on tiktok"].contains(where: scene.window.lowercased().contains)
        // A contact form asks for an email address too, and Return only begins a new line in it.
        let asksForMail = scene.elements.contains { e in isText(e) && ["mail", "correo", "courriel", "почт", "メール", "邮", "郵", "이메일", "البريد", "דוא", "อีเมล", "ईमेल"].contains(where: e.label.lowercased().contains) }
        func isLine(_ e: Element) -> Bool { ["text field", "combo box"].contains(e.role) && !mayTakeAddress(e) && !takesMessages(e.label) && !takesComments(e.label) }
        return (field.map { [$0] } ?? scene.elements.filter(isText)).contains { f in
            let lines = f.role == "text area", isForm = asksForMail || isBareName(f.label) && scene.elements.contains(where: isLine)
            // Comments with many lines are sent with a button, except on these pages.
            return takesMessages(f.label) && !(lines && isForm) || takesComments(f.label) && (!lines || social)
        }
    }

    /// "Search messages" is a search, "Message #find-a-job" is not.
    private static func searches(_ e: Element) -> Bool {
        isSearch(e) && (e.role == "search field" || !takesMessages(e.label) || ["search", "find"].contains(e.label.lowercased().split { !$0.isLetter }.first ?? ""))
    }
    /// "Message" and "Ihre Nachricht" are names of fields in forms. "Message…" and "Message Sam" invite to write to someone.
    private static func isBareName(_ label: String) -> Bool {
        let row = RiskyWords.plain(label).split { !$0.isLetter && !$0.isNumber }
        guard row.count <= 2, let last = row.last, !["…", "..."].contains(where: label.contains) else { return false }
        return ["message", "messages"].contains(last) || !RiskyWords.found(String(last), RiskyWords.messageSpaced, RiskyWords.messageJoined).isEmpty || ["un message", "votre message", "ton message"].contains(row.joined(separator: " "))
    }
    /// "Message Sam" and "Type a message", but not "Gift message", "Commit message", "Message body" or a question to an assistant.
    private static func takesMessages(_ label: String) -> Bool {
        let row = RiskyWords.plain(label).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard Set(row).isDisjoint(with: ["commit", "chatgpt", "gpt", "copilot", "gemini", "grok", "deepseek", "perplexity"]) else { return false }
        // Live chats next to a video, and help windows.
        if ["chat", "live chat", "send a chat"].contains(row.joined(separator: " ")) || ["enter to send", "return to send", "here and press enter"].contains(where: row.joined(separator: " ").contains) { return true }
        if let i = row.firstIndex(where: { ["message", "messages"].contains($0) }),
           row[..<i].allSatisfy(["type", "write", "send", "enter", "compose", "start", "say", "text", "a", "an", "the", "your", "new", "direct", "private", "encrypted", "unencrypted", "to"].contains),
           !row[i...].dropFirst().prefix(1).contains(where: ["body", "text", "content", "template", "title", "subject", "history", "preview"].contains) { return true }
        return !RiskyWords.found(label, RiskyWords.messageSpaced, RiskyWords.messageJoined).isEmpty
    }
    private static func takesComments(_ label: String) -> Bool {
        !words(label).isDisjoint(with: ["comment", "reply"]) || !RiskyWords.found(label, RiskyWords.commentSpaced, RiskyWords.commentJoined).isEmpty
    }
    /// The user should see what may go out.
    private static func sendQuestion(_ action: Action, _ scene: Scene) -> String {
        if case .type = action { return describe(action, in: scene) }
        return "\(describe(action, in: scene)), which may send " + (scene.justTyped.isEmpty ? "what is typed there" : "“\(scene.justTyped.prefix(80))”")
    }

    /// The web addresses an action may go to, also when one is typed into a browser.
    private static func addresses(_ action: Action, _ scene: Scene) -> [URL] {
        guard case .type(let text) = action else { if case .openLink(let url) = action { return [url] } else { return [] } }
        let field = scene.focused.map { isText($0) && mayTakeAddress($0) } ?? true
        guard Privacy.isBrowser(scene.bundleID), scene.cursorIsInAddress || field else { return [] }
        func address(_ text: String) -> URL? {
            // Words after a space can still belong to the address.
            guard let start = text.split(whereSeparator: \.isWhitespace).first, let url = Links.safe(String(start)), let host = url.host,
                  start.contains("://") || url.port != nil || host.contains(":") || host.split(separator: ".").count > (host.contains(where: \.isLetter) ? 1 : 3),
                  // "U.S." and "e.g." are no addresses.
                  start.contains("://") || host.contains(":") || url.port != nil || !host.contains(where: \.isLetter) || host.split(separator: ".").last!.count > 1 else { return nil }
            return url
        }
        // The first piece may be there already.
        let before = scene.justTyped.isEmpty ? (field ? scene.focused?.value ?? "" : "") : scene.justTyped
        return [address(text), before.isEmpty || before.contains(".") && scene.justTyped.isEmpty ? nil : address(before + text)].compactMap { $0 }
    }

    /// AutoFill from a menu that is open, with a click or with a key on the marked line.
    private static func choosesFill(_ action: Action, _ scene: Scene) -> Bool {
        var said = ""
        let target: Element?
        switch action {
        case .keys(let k): target = ["return", "space"].contains(k.key) ? scene.focused : nil
        case .type(let t): target = t.contains(where: \.isWhitespace) ? scene.focused : nil
        default:
            target = scene.target(of: action)
            if case .clickPoint(_, _, let t) = action { said = t }
            if case .click(_, on: .point(_, _, let t)) = action { said = t }
        }
        guard let e = target else { return fillsIn(said) }
        return fillsIn(said) || (!isText(e) && (fillsIn(e.name) || (!words(e.name).isDisjoint(with: ["fill", "use", "insert"]) && (namesPasswords(e.name) || !words(e.name).isDisjoint(with: ["login", "logins"]))))) || (e.role == "menu item" && namesPasswords(e.name))
    }

    private static func rule(_ action: Action, _ scene: Scene) -> Verdict {
        let bundle = scene.bundleID.lowercased()
        let inTerminal = isTerminal(scene), sending = isSending(scene)
        if scene.elements.contains(where: \.secure), choosesFill(action, scene) { return .never("Password fields are for you to fill in.") }
        switch action {
        case .openApp, .scroll, .wait: return .go
        case .openLink(let url):
            if Links.safe(url.absoluteString) == nil { return .never("Only web addresses can be opened.") }
            return carriesData(url) ? .ask("Open \(url.host ?? "a page") with this in the address: \(tail(url).prefix(80))") : .go
        case .press(let id), .focus(let id):
            guard let e = scene.element(id) else { return .never("There is no control \(id) on screen.") }
            if e.secure { return .never("Password fields are for you to fill in.") }
            // What does not take the cursor gets clicked, so going to a button may press it.
            if case .focus = action, isText(e) { return .go }
            return isRisky(e.name) || losesWork(e.name) || e.isNameless ? .ask(describe(action, in: scene)) : .go
        case .clickPoint(let x, let y, let target):
            guard let p = scene.screenPoint(x: x, y: y) else { return .never("That spot is outside the screenshot.") }
            let under = scene.element(at: p)
            if under?.secure == true { return .never("Password fields are for you to fill in.") }
            // Also when the AI words it a little differently, or the click would be held back again and again.
            if target.lowercased().contains("without a name") { return .ask(describe(action, in: scene)) }
            // Neither the AI nor the Mac says what is there.
            if target == NativeStep.unnamedSpot, under == nil { return .ask(describe(action, in: scene)) }
            return isRisky(target) || isRisky(under?.name ?? "") || losesWork(target) || losesWork(under?.name ?? "") || under?.isNameless == true ? .ask(describe(action, in: scene)) : .go
        // It only opens a menu.
        case .click(.right, on: let spot):
            if case .never(let why) = rule(spot.plain, scene) { return .never(why) }
            return .go
        case .click(.double, on: let spot):
            let plain = rule(spot.plain, scene)
            if case .ask = plain { return .ask(describe(action, in: scene)) }
            return plain
        case .menu(let path):
            // Edit > Paste and AutoFill would fill it in.
            if scene.focused?.secure == true { return .never("Password fields are for you to fill in.") }
            // "AutoFill Form" may fill a password field that the cursor is not in.
            if scene.elements.contains(where: \.secure), path.contains(where: { fillsIn($0) || namesPasswords($0) }) { return .never("Password fields are for you to fill in.") }
            // The name of the menu itself does nothing, and one is called "Format".
            let items = path.dropFirst(), last = path.last?.lowercased() ?? ""
            let first = path.first?.lowercased() ?? ""
            return inTerminal || first == "apple" || first == "" || last.hasPrefix("quit") || items.contains { isRisky($0) || losesWork($0) } || bins.contains(last) ? .ask(describe(action, in: scene)) : .go
        case .type(let text):
            if scene.focused?.secure == true { return .never("Password fields are for you to fill in.") }
            if inTerminal { return .ask(describe(action, in: scene)) }
            if text.contains(where: \.isNewline), sending { return .ask(describe(action, in: scene)) }
            // Typed line breaks and spaces press buttons like the keys do.
            for (typed, key) in [(text.contains(where: \.isNewline), "return"), (text.contains(" ") && (!scene.cursorIsLost || !text.contains { !$0.isWhitespace }), "space")] where typed {
                let v = rule(.keys(KeyCombo(key)), scene)
                if v != .go { return v }
            }
            return .go
        case .keys(let k):
            if scene.focused?.secure == true, k.key != "escape", k.key != "tab" { return .never("Password fields are for you to fill in.") }
            // Safari's shortcut for AutoFill Form.
            // The second one is 1Password's.
            if (k.key == "a" && k.modifiers == [.command, .shift] && Privacy.isBrowser(scene.bundleID)) || (["\\", "backslash"].contains(k.key) && k.modifiers.contains(.command)), scene.elements.contains(where: \.secure) { return .never("Password fields are for you to fill in.") }
            if inTerminal { return .ask(describe(action, in: scene)) }
            // Outside of text it deletes what is selected: a mail, an event, a photo.
            if ["delete", "forwarddelete"].contains(k.key), !k.modifiers.contains(.command), !scene.cursorIsInAddress || scene.cursorMayHaveMoved {
                if scene.cursorIsLost || scene.cursorMayHaveMoved { return .look }
                if deletesSelection(scene) { return .ask("Press \(k.text) in \(scene.app), which may delete what is selected") }
            }
            // Both keys press the button that has the cursor.
            if k.modifiers.isEmpty, ["space", "return"].contains(k.key) {
                // Without a risky button around, it cannot press one.
                if scene.cursorIsLost, scene.elements.isEmpty || scene.elements.contains(where: { isRisky($0.name) || $0.isNameless }) { return .look }
                if let f = scene.focused, !isText(f), isRisky(f.name) || losesWork(f.name) || f.isNameless { return .ask(describe(.press(f.id), in: scene)) }
            }
            if k.key == "return" {
                let searching = isSearch(scene.focused) || scene.cursorIsInAddress
                // Return also presses a window's main button, and that may be this one.
                if !searching, scene.focused?.role != "text area", let b = mainButton(scene) {
                    return .ask("Press Return in \(scene.app), which may press “\(b.prefix(60))”")
                }
                if k.modifiers.contains(.command) || (sending && !isSearch(scene.focused)) { return .ask(describe(action, in: scene)) }
            }
            if k.modifiers.contains(.command), ["delete", "forwarddelete", "q"].contains(k.key) { return .ask(describe(action, in: scene)) }
            if k.modifiers == [.command, .shift], k.key == "d", bundle == "com.apple.mail" { return .ask("Send this email") }
            return .go
        }
    }

    /// Apps where the Delete key takes away things that others sent or that are gone from every device.
    private static let keepsThings: Set<String> = ["com.apple.mail", "com.microsoft.outlook", "com.apple.ical", "com.apple.photos", "com.apple.reminders", "com.apple.notes", "com.apple.addressbook", "com.apple.voicememos"]
    private static let sheets: Set<String> = ["com.apple.numbers", "com.apple.iwork.numbers", "com.microsoft.excel"]

    private static func deletesSelection(_ scene: Scene) -> Bool {
        let bundle = scene.bundleID.lowercased()
        // Finder only deletes with Command.
        if bundle == "com.apple.finder" { return false }
        // In a table it only empties the cell.
        if let f = scene.focused { return !isText(f) && !(f.role == "cell" && sheets.contains(bundle)) }
        // Not every app says where the cursor is. Then only these are asked about, and no draft of a mail: it has more fields than the search.
        let isDraft = ["com.apple.mail", "com.microsoft.outlook"].contains(bundle) && scene.elements.contains { isText($0) && !isSearch($0) }
        return keepsThings.contains(bundle) && !isDraft
    }

    /// A risky button that Return would press. Without word from the window it may be any, except the Share buttons of toolbars.
    private static func mainButton(_ scene: Scene) -> String? {
        if let b = scene.mainButton { return isRisky(b) ? b : nil }
        return scene.elements.first { $0.role == "button" && $0.enabled && isRisky($0.name) && !isShare($0.name) }?.name
    }

    public static func isText(_ e: Element) -> Bool { ["text field", "text area", "search field", "combo box"].contains(e.role) }

    static func tail(_ url: URL) -> String { (url.path + (url.query.map { "?" + $0 } ?? "") + (url.fragment.map { "#" + $0 } ?? "")).removingPercentEncoding ?? "" }

    /// A page could talk the AI into opening an address that carries what is on screen.
    static func carriesData(_ url: URL) -> Bool {
        let t = tail(url)
        return t.count > 200 || t.range(of: #"[^\s/?=&]+@[^\s/?=&]+\.\w|\d(?:[ -]?\d){8,}"#, options: .regularExpression) != nil
    }

    /// Return only searches here. This takes a question away, so it knows English only: "ara" is Turkish for search, and a name.
    static func isSearch(_ e: Element?) -> Bool {
        guard let e else { return false }
        if e.role.lowercased().contains("search") { return true }
        let row = e.label.lowercased().split { !$0.isLetter && !$0.isNumber }
        if ["search", "find"].contains(row.first ?? "") { return true }
        // "Message #search-team" and "How did you find us?" are no searches, and Return sends there.
        return row.contains("search") && !e.label.contains("?") && !takesMessages(e.label) && !takesComments(e.label)
    }
    /// A web address may be typed here. This only adds questions.
    static func mayTakeAddress(_ e: Element) -> Bool {
        isSearch(e) || !words(e.label).isDisjoint(with: ["address"]) || !RiskyWords.found(e.label, RiskyWords.addressSpaced, RiskyWords.addressJoined).isEmpty
    }
    /// Share buttons sit in many toolbars, where Return does not press them.
    private static func isShare(_ name: String) -> Bool {
        if words(name).contains("share") { return true }
        let plain = RiskyWords.plain(name), found = riskyParts(plain)
        return words(name).union(words(plain)).isDisjoint(with: riskyWords) && !name.lowercased().contains("log out") && !RiskyWords.isUnreadable(plain)
            && !found.isEmpty && found.allSatisfy(RiskyWords.sharing.contains)
    }

    /// What an action does, in words the user can judge.
    public static func describe(_ action: Action, in scene: Scene) -> String {
        func name(_ id: Int) -> String {
            guard let e = scene.element(id) else { return "control \(id)" }
            return e.isNameless ? "a \(e.role) without a name" : e.name.isEmpty ? "a \(e.role)" : "“\(e.name.prefix(60))”"
        }
        switch action {
        case .openApp(let n): return "Open \(n)"
        case .openLink(let u): return "Open \(u.host ?? u.absoluteString)"
        case .press(let id): return "Press \(name(id)) in \(scene.app)"
        case .focus(let id): return "Go to \(name(id))"
        case .clickPoint(_, _, let t): return "Click “\(t.prefix(60))” in \(scene.app)"
        case .click(let kind, let spot):
            let what: String = switch spot { case .control(let id): name(id); case .point(_, _, let t): "“\(t.prefix(60))”" }
            return "\(kind == .double ? "Double-click" : "Right-click") \(what) in \(scene.app)"
        case .menu(let path): return "Choose “\(path.map { String($0.prefix(40)) }.joined(separator: " > "))” in \(scene.app)"
        case .type(let t): return "Type “\(t.prefix(80))” in \(scene.app)"
        case .keys(let k): return "Press \(k.text) in \(scene.app)"
        case .scroll(let d, _): return "Scroll \(d.rawValue)"
        case .wait: return "Wait a moment"
        }
    }
}
