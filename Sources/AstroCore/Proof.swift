import Foundation

/// What the user wants, as far as plain words show it. When in doubt it is unknown, and then only steps and effects count.
enum Wish: Equatable {
    /// A question, or something to open, find or read. Nothing has to change for it.
    case look
    /// Something has to be different afterwards. `sure`: words alone can't be the result, as with "turn on".
    case change(sure: Bool)
    case unknown

    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let polite = ["i want you to", "i need you to", "i would like to", "i'd like to", "go ahead and", "i want to", "i need to", "can you", "could you", "would you", "will you",
                                 "please", "hey", "astro", "okay", "ok", "now", "just", "also", "so", "um", "uh", "let's", "bitte", "por favor"].map { $0.split(separator: " ").map(String.init) }
    private static let changing = set("""
    change create add save rename choose select pick enable disable activate deactivate set write put move remove delete mute unmute
    text message email send reply answer remind mark book sort close undo
    schalte ändere erstelle speichere wähle benenne aktiviere deaktiviere stelle schreibe füge lösche
    change crée ajoute enregistre renomme choisis active désactive mets écris supprime
    cambia crea añade agrega guarda renombra elige activa desactiva pon escribe borra
    aggiungi salva rinomina scegli attiva disattiva imposta scrivi
    mude muda crie cria adicione adiciona salve renomeie escolha ative ativa desative
    verander maak voeg bewaar hernoem kies zet schrijf
    """.replacingOccurrences(of: "\n", with: " "))
    private static let sure = set("enable disable activate deactivate rename save mute unmute")
    /// Languages without spaces, or with the verb at the end.
    private static let changingParts = ["変更して", "追加して", "作成して", "作って", "保存して", "オンにして", "オフにして", "创建", "添加", "保存", "重命名", "开启", "关闭", "변경해", "추가해", "저장해", "만들어", "바꿔", "켜줘", "꺼줘"]
    private static let openingParts = ["開いて", "開く", "打开", "打開", "열어"]
    private static let looking = set("""
    open go show launch find search look google read scroll explain summarize translate tell check compare describe
    öffne zeig zeige suche finde lies erkläre übersetze ouvre montre cherche trouve lis explique traduis abre abrir muestra busca lee explica traduce
    apri mostra cerca trova leggi spiega traduci abra mostre procure leia toon zoek lees vertaal
    """.replacingOccurrences(of: "\n", with: " "))
    private static let questions = set("""
    what what's how how's why where where's who who's when which is are am does did was were has had can could should will whose
    was wie warum wo wer wann welche welcher ist sind que quel quelle quels comment pourquoi où qui quand est qué cómo dónde quién cuándo cuál
    come perché dove chi quando quale cosa qual quem onde wat hoe waarom waar wie
    """.replacingOccurrences(of: "\n", with: " "))
    static let off = set("off disable deactivate mute aus deaktiviere désactive desactiva apaga disattiva spegni desative desliga uit")

    /// Words that belong together, split at signs and at "and".
    private static func clauses(_ text: String) -> [[String]] {
        var all: [[String]] = [[]]
        for piece in text.lowercased().replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace) {
            let word = piece.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?…。、？！¿¡\"“”()"))
            if ["and", "then", "und", "dann", "et", "puis", "y", "luego", "e", "poi", "en", "dan"].contains(word) { all.append([]); continue }
            if !word.isEmpty { all[all.count - 1].append(word) }
            if let last = piece.last, ".,;:!?…。、？！".contains(last) { all.append([]) }
        }
        return all.filter { !$0.isEmpty }
    }

    private static func bare(_ clause: [String]) -> (words: [String], wasAsked: Bool) {
        var w = clause, asked = false
        while let start = polite.first(where: { w.starts(with: $0) }) {
            if start.last == "you" { asked = true }
            w.removeFirst(start.count)
        }
        return (w, asked)
    }

    /// "Turn it on", "turn off the lights", "switch to dark mode". Not "switch to Safari" or "turn to page 5".
    private static func switches(_ w: [String]) -> Bool {
        w.indices.contains { i in
            guard ["turn", "switch"].contains(w[i]) else { return false }
            let rest = Array(w[(i + 1)...].prefix(7))
            if rest.contains("mode") || rest.contains("theme") { return true }
            guard rest.first != "to" else { return false }
            return rest.indices.contains { n in
                ["on", "off", "up", "down"].contains(rest[n]) && (n == 0 || n == rest.count - 1 || ["in", "for", "now", "at", "please", "again"].contains(rest[n + 1]))
            }
        }
    }

    /// "Choose the second video": pressing it is all there is to do, also when that opens it.
    static func picks(_ text: String) -> Bool {
        clauses(text).map(bare).contains { ["choose", "select", "pick", "wähle", "choisis", "elige", "scegli", "escolha", "kies"].contains($0.words.first ?? "") }
    }

    static func read(_ text: String) -> Wish {
        let all = clauses(text).map(bare)
        guard let first = all.first(where: { !$0.words.isEmpty }), let start = first.words.first else { return .unknown }
        let isQuestion = text.trimmingCharacters(in: .whitespacesAndNewlines).last.map { "?？".contains($0) } ?? false
        // "Do you see it" asks, "do both" does not.
        let isAsking = questions.contains(start) || (["do", "have"].contains(start) && first.words.count > 1 && ["i", "you", "we", "they", "these", "those", "my"].contains(first.words[1]))
        if isAsking || (isQuestion && !first.wasAsked) || text.lowercased().contains("how to ") { return .look }
        // Nobody can tell from the words alone which half still counts.
        if Speech.corrects(text, after: 0, settled: true).yes { return .unknown }
        if openingParts.contains(where: text.contains) { return .look }
        // "Tell Sam I'm late" is a message, "tell me the time" is an answer.
        if start == "tell", first.words.count > 1, !["me", "us"].contains(first.words[1]) { return .change(sure: false) }
        // "Move to the next tab" and "move down" only go somewhere.
        let goes = start == "move" && first.words.count > 1 && ["to", "down", "up", "left", "right", "back", "forward", "on"].contains(first.words[1])
        let looks = goes || looking.contains(start), rest = looks ? Array(all.dropFirst()) : all
        let isShown = ["show", "tell", "explain", "search", "find", "google", "look", "read", "translate", "zeig", "zeige", "suche", "erkläre", "cherche", "montre", "busca", "muestra", "cerca", "mostra"].contains(start)
        // "Show me how to open Settings and turn on dark mode" is about knowing it.
        if isShown, text.lowercased().contains("how ") { return .look }
        if rest.contains(where: { switches($0.words) || $0.words.first.map(sure.contains) ?? false }) { return .change(sure: true) }
        if rest.contains(where: { $0.words.first.map(changing.contains) ?? false }) || changingParts.contains(where: text.contains) { return .change(sure: false) }
        return looks ? .look : .unknown
    }
}

/// Compares what was asked with what was carried out, when the AI says that it is done.
/// It only speaks up with something concrete in hand. A question too many costs the user time in every request.
struct Proof {
    private struct Step {
        var what: String, app: String, window: String, acts: Bool, changed: Bool?, risky: Bool
        /// Pressing it may only show another page, and it did.
        var mayOpen = false, opened = false
        /// It selected everything.
        var selects = false
        var target: Element?
        /// How many things this step may have made. A list can be typed at once.
        var pieces = 1
        var screen: Scene?
    }
    private var steps: [Step] = []
    private var last: Scene?
    private var places = "", apps: Set<String> = []
    private var isUnclear = false, looked = 0

    /// The user did something on the Mac themselves, so the steps no longer tell everything.
    mutating func userHelped() { isUnclear = true }

    /// Astro opened this by itself while the user was talking.
    mutating func opened(_ what: String) {
        steps.append(Step(what: what, app: "", window: "", acts: false, changed: nil, risky: false))
        places += "\n" + what.lowercased()
    }

    /// The names of the apps on this Mac.
    mutating func knows(_ surroundings: String) {
        apps = Set(surroundings.split { ",:.()".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 3 && $0.first!.isUppercase })
    }

    mutating func saw(_ s: Scene) {
        // Another window title after a press in a list means that it opened a page.
        for i in steps.indices.dropFirst(max(min(looked, steps.count - 1), 0)) where steps[i].mayOpen && steps[i].app == s.app && steps[i].window != s.window { steps[i].opened = true }
        (last, looked) = (s, steps.count)
        places += "\n" + (s.app + " " + s.window).lowercased()
    }

    mutating func did(_ action: Action, _ what: String, in s: Scene, changed: Bool?, risky: Bool = false) {
        if case .wait = action { return }
        var step = Step(what: what, app: s.app, window: s.window, acts: Self.acts(action, s), changed: changed, risky: risky, target: s.target(of: action))
        let role = step.target?.role ?? ""
        switch action {
        case .openApp(let name): places += "\n" + name.lowercased()
        case .openLink(let url): places += "\n" + url.absoluteString.lowercased()
        case .press, .clickPoint: step.mayOpen = ["cell", "link", "tab"].contains(role) || (role == "button" && s.bundleID == "com.apple.systempreferences")
        case .click: step.mayOpen = true
        case .keys(let k): step.selects = k == KeyCombo("a", [.command])
        case .menu(let path): step.selects = path.last?.lowercased() == "select all"
        case .type(let t): step.pieces = max(t.split { $0.isNewline || $0 == "," || $0 == ";" }.count, 1)
        default: break
        }
        if changed == false { step.screen = s }
        steps.append(step)
    }

    /// Whether a step can change something. Opening, looking around and searching can't. When in doubt it can.
    private static func acts(_ action: Action, _ s: Scene) -> Bool {
        let searching = Safety.isSearch(s.focused) || s.cursorIsInAddress || s.focused.map { Safety.isText($0) && Safety.mayTakeAddress($0) } ?? false
        switch action {
        case .openApp, .openLink, .scroll, .wait, .focus, .click(.right, on: _): return false
        case .press, .clickPoint, .click: return s.target(of: action).map { !Safety.isText($0) } ?? true
        case .menu: return true
        case .type: return !searching
        case .keys(let k):
            if ["tab", "escape", "pageup", "pagedown", "home", "end"].contains(k.key) || (k.key == "return" && searching) { return false }
            return !(k.modifiers == [.command] && ["f", "g", "l", "t", "r", "a", "c", ",", "[", "]", "space"].contains(k.key))
        }
    }

    // MARK: - When the AI says it is done

    /// What is missing, for the AI. Nil when nothing speaks against it. `end` holds the AI's last words.
    func missing(wish text: String, plan: [String], end: String, now: Scene? = nil) -> String? {
        let wish = Wish.read(text)
        guard !isUnclear, let now = now ?? last, !now.isPrivate, wish != .look, !Self.isOpen(end) else { return nil }
        let said = Self.words(text), wantsOff = !said.isDisjoint(with: Wish.off)
        func fits(_ e: Element) -> Bool {
            let name = Self.words(e.name)
            return !name.isSubset(of: ["on", "off", "the", "a", "it", "to", "in"]) && (name.isSubset(of: said) || said.contains(Speech.words(e.name).joined()))
        }
        let switches = now.elements.filter { Self.isSwitch($0) && fits($0) && Self.isOn($0) != nil }
        let isThere = switches.contains { Self.isOn($0) == !wantsOff }
        let unmet = isThere ? nil : switches.first

        // A step that did nothing, with no other one after it.
        if let i = steps.lastIndex(where: \.acts) {
            let s = steps[i]
            if let e = s.target, Self.isSwitch(e), s.app == now.app, s.window == now.window, !s.risky, let before = Self.isOn(e), !(before && e.role == "radio button") {
                let same = now.elements.filter { $0.role == e.role && $0.name == e.name }
                if same.count == 1, Self.isOn(same[0]) == before { return "“\(e.name.prefix(60))” was pressed, but it is still \(before ? "on" : "off")." }
            }
            if s.changed == false, !s.risky, !s.mayOpen, !isThere, s.target.map(Self.isSwitch) != true, !Self.isSilent(s.what), let old = s.screen, Self.isSame(old, now) {
                return "This step changed nothing on the screen, and no other step was done after it: \(s.what)."
            }
        }

        // It was only opened or looked at.
        let picks = Wish.picks(text)
        let acts = steps.filter { s in
            if picks, s.selects { return true }
            guard s.acts else { return false }
            guard s.mayOpen else { return true }
            if unmet != nil { return false }
            if picks { return true }
            return !s.opened || !Self.words(s.target?.name ?? "").isDisjoint(with: said)
        }
        if acts.isEmpty, !isThere, case .change(let sure) = wish, sure || !steps.isEmpty {
            let done = steps.suffix(6).map(\.what).joined(separator: "; ")
            return (done.isEmpty ? "You did no step at all." : "So far you only opened, searched or looked at something: \(done). Nothing was changed, chosen, made or saved.")
                + (unmet.map { " On the screen, “\($0.name.prefix(60))” is still \(Self.isOn($0) == true ? "on" : "off")." } ?? "")
        }

        // Parts of the plan.
        for part in plan {
            if let app = apps.first(where: { Self.names($0, part) && !places.contains($0.lowercased()) }) { return "Nothing was done for this part of your plan: “\(part)”. \(app) was never opened." }
        }
        let parts = plan.filter { if case .change = Wish.read($0) { true } else { false } }
        if !isThere, parts.count > acts.reduce(0, { $0 + $1.pieces }) { return "These parts of your plan need \(parts.count) changes, but you did only \(acts.count) \(acts.count == 1 ? "step" : "steps") that can change something: \(parts.map { "“\($0)”" }.joined(separator: ", "))." }
        return nil
    }

    /// The people a message is for: "Tell Mia and Sam that I'm late". Only names with a capital letter, as recognition writes them.
    static func people(_ text: String) -> [String] {
        let name = #"\p{Lu}[\p{L}'’-]+"#
        guard let r = text.range(of: #"(?i:\b(tell|text|message|email)) (?i:both )?"# + name + "((, and |, | and )" + name + ")*", options: .regularExpression) else { return [] }
        return text[r].replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init).dropFirst().filter { $0.first!.isUppercase && !["I", "I'm", "I’m", "And", "Both"].contains($0) }
    }

    /// Whether the request is a message to somebody that should go out now.
    static func isMessage(_ text: String) -> Bool {
        let t = text.lowercased().replacingOccurrences(of: "’", with: "'")
        guard !["don't", "do not", "draft", "not send", "without sending", "not yet"].contains(where: t.contains), !Speech.corrects(text, after: 0, settled: true).yes else { return false }
        return !people(text).isEmpty || t.range(of: #"^((please|hey|can you|could you) )*(tell|text|message) (my|him|her|them) "#, options: .regularExpression) != nil
    }

    /// A message that never went out, or not to everybody. `reached` holds the chats in which something was sent.
    func unsent(wish text: String, reached: [String], end: String, now: Scene? = nil) -> String? {
        // On a web page nobody knows for sure what sends.
        guard !isUnclear, let now = now ?? last, !now.isPrivate, !Privacy.isBrowser(now.bundleID), Self.isMessage(text), !end.contains(where: { "?？".contains($0) }), !Agent.soundsLikeGivingUp(end) else { return nil }
        let careful = " Look at the chat first, and never send the same message to the same person twice."
        // "Tell Spotify to play the next song" is meant for an app.
        let names = Self.people(text).map { $0.lowercased() }
        if !names.isEmpty, names.allSatisfy({ name in (apps.union([now.app])).contains { let w = Speech.words($0); return w.first == name || w.last == name } }) { return nil }
        if reached.isEmpty { return "They wanted a message to be sent, but nothing was sent." + careful }
        let all = Self.people(text), left = all.filter { name in !reached.contains { Self.words($0).contains(name.lowercased()) } }
        // With one name, the chat may be called something else.
        guard all.count > 1, !left.isEmpty, reached.count < all.count else { return nil }
        return "The message has not gone to \(left.joined(separator: " and ")) yet." + careful
    }

    private static func words(_ s: String) -> Set<String> { Set(Speech.words(s)) }
    private static func isSwitch(_ e: Element) -> Bool { ["checkbox", "switch", "radio button"].contains(e.role) }
    private static func isOn(_ e: Element) -> Bool? { ["on": true, "1": true, "true": true, "off": false, "0": false, "false": false][e.value.lowercased()] }

    /// The AI asks the user something, says that it is not done, or that it was so before.
    private static func isOpen(_ end: String) -> Bool {
        if end.contains(where: { "?？".contains($0) }) || Agent.soundsLikeGivingUp(end) { return true }
        let w = Speech.words(end)
        return w.contains { $0.hasSuffix("n't") } || !Set(w).isDisjoint(with: ["not", "cannot", "need", "needs", "unable", "password", "already", "nicht", "kein", "keine", "schon", "bereits", "pas", "déjà", "no", "ya", "non", "già", "não", "já", "niet", "geen", "al"])
            || ["已经", "没有", "无法", "すでに", "ません", "이미", "없습니다"].contains(where: end.contains)
    }

    /// Copying and loading again work without a sign.
    private static func isSilent(_ what: String) -> Bool {
        ["copy", "copied", "refresh", "reload", "download", "kopier", "copier", "copiar", "copia", "kopieer", "コピー", "复制", "拷贝", "복사"].contains(where: what.lowercased().contains)
    }

    /// A slow app may show the result after all.
    private static func isSame(_ a: Scene, _ b: Scene) -> Bool {
        a.app == b.app && a.window == b.window && a.text == b.text && a.selection == b.selection && a.elements.map { [$0.role, $0.label, $0.value, "\($0.enabled)"] } == b.elements.map { [$0.role, $0.label, $0.value, "\($0.enabled)"] }
            && Picture.same(a.image.flatMap(Picture.print), b.image.flatMap(Picture.print))
    }

    /// "Put it in Calendar" names the app. "Mail the file" may not.
    private static func names(_ app: String, _ part: String) -> Bool {
        let w = part.split { !$0.isLetter && !$0.isNumber }.map(String.init), a = app.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !a.isEmpty, w.count > a.count else { return false }
        return (1...(w.count - a.count)).contains { Array(w[$0..<($0 + a.count)]) == a }
    }
}
