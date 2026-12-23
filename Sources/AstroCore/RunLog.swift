import Foundation

/// What happened in one request, from the first words to the end.
/// It holds what the user said, but no pictures and not what Astro typed. Secrets are taken out where they can be told apart.
public struct RunLog: Codable, Identifiable, Equatable, Sendable {
    public enum End: String, Codable, Sendable { case working, waiting, done, failed, stopped }
    public enum Result: String, Codable, Sendable {
        case worked, failed
        /// It was carried out, but nothing on screen changed.
        case unconfirmed
    }

    public struct Heard: Codable, Equatable, Sendable { public let at: Date; public let text: String }
    public struct Seen: Codable, Equatable, Sendable { public let at: Date; public let app: String; public let window: String
        /// Who brought it to the front: astro, user or other.
        public var by: String?
    }
    /// When Astro noticed that it was going round in circles.
    public struct Guarded: Codable, Equatable, Sendable { public let at: Date; public let text: String }
    public struct Answer: Codable, Equatable, Sendable {
        public let at: Date
        public let model: String
        /// Until the first words came, and until the answer was over. In milliseconds.
        public var firstWords: Int?
        public var total: Int
        public var problem: String?
        /// Whether a picture of the screen went along, and why Astro stopped reading the answer.
        public var picture: Bool?
        public var ended: String?
    }
    public struct Step: Codable, Equatable, Sendable {
        public let at: Date
        public let what: String
        public let place: String
        /// How it was done, such as "pressed directly" or "clicked".
        public var how: String
        public var milliseconds: Int
        public var result: Result
        public var problem: String?
    }

    public let id: UUID
    public let started: Date
    public let version: String
    public var heard: [Heard] = []
    public var seen: [Seen] = []
    public var answers: [Answer] = []
    public var steps: [Step] = []
    public var guarded: [Guarded]?
    /// Permissions that were not given while this ran.
    public var missing: [String]?
    public var end = End.working
    public var ending = ""
    public var ended: Date?

    public init(id: UUID = UUID(), started: Date = Date(), version: String = "") {
        self.id = id
        self.started = started
        self.version = version
    }

    public var title: String { heard.last?.text ?? "Request" }
    /// A step that failed on the way counts too, so it can be found.
    public var hasFailure: Bool { end == .failed || steps.contains { $0.result == .failed } || answers.contains { $0.problem != nil } }
    public var firstAction: Int? { steps.first.map { Self.ms(from: started, to: $0.at) } }
    public var total: Int? { ended.map { Self.ms(from: started, to: $0) } }

    static func ms(from a: Date, to b: Date) -> Int { max(0, Int((b.timeIntervalSince(a) * 1000).rounded())) }

    /// The log in plain words, for Copy.
    public var text: String {
        let clock = Date.FormatStyle(date: .omitted, time: .standard)
        var l = ["\(title)", "\(started.formatted(date: .abbreviated, time: .standard)), Astro \(version)", "Ended: \(end.rawValue)\(ending.isEmpty ? "" : ". " + ending)"]
        if let total { l.append("Took \(total) ms, first action after \(firstAction.map { "\($0) ms" } ?? "none")") }
        l.append("\nHeard")
        l += heard.map { "  \($0.at.formatted(clock))  \($0.text)" }
        l.append("\nSaw")
        l += seen.map { "  \($0.at.formatted(clock))  \($0.app)\($0.window.isEmpty ? "" : ", " + $0.window)\($0.by.map { " (opened by \($0 == "user" ? "you" : $0))" } ?? "")" }
        l.append("\nAI")
        l += answers.map { "  \($0.at.formatted(clock))  \($0.model): first words \($0.firstWords.map { "\($0) ms" } ?? "never"), all \($0.total) ms\($0.picture == false ? ", no picture sent" : "")\($0.ended.map { ". " + $0 } ?? "")\($0.problem.map { ". " + $0 } ?? "")" }
        l.append("\nSteps")
        l += steps.map { "  \($0.at.formatted(clock))  \($0.result.rawValue): \($0.what) in \($0.place)\($0.how.isEmpty ? "" : " (\($0.how))"), \($0.milliseconds) ms\($0.problem.map { ". " + $0 } ?? "")" }
        if let guarded, !guarded.isEmpty { l.append("\nLoops noticed"); l += guarded.map { "  \($0.at.formatted(clock))  \($0.text)" } }
        if let missing, !missing.isEmpty { l.append("\nPermissions not given: " + missing.joined(separator: ", ")) }
        return l.joined(separator: "\n")
    }
}

/// Takes what must never be written down out of a text.
public enum Secrets {
    private static let hidden = "[hidden]"
    /// The word for a password in other languages. Some are written without spaces.
    static let foreign = #"(?:passwort|passwört|kennwort|kennwört|mots? de passe|code secret|geheimzahl|contraseñ|contraseny|senha|palavra-passe|parola d'ordine|wachtwoord|adgangskode|kodeord|passord|lösenord|salasan|hasł[oa]|hesl[oa]|lozink|geslo|jelsz|(?<!\bla )(?<!\buna )(?<!\bquesta )(?<!\bogni )parol[aă]|şifre|kata sandi|kata laluan|mật khẩu|κωδικ|парол)\w*"#
    static let joined = "كلمة المرور|كلمة السر|סיסמה|סיסמא|पासवर्ड|パスワード|暗証番号|密码|密碼|비밀번호|암호|รหัสผ่าน"
    private static let rules: [(NSRegularExpression, String)] = [
        // Everything after "password" goes, because a spoken password can be many words.
        (#"(?is)\b(pass\s?words?|pass\s?codes?|pass\s?phrases?|api\s?keys?|secret\s?keys?|private\s?keys?|recovery\s?(?:key|phrase|code)s?)\b(?=.*\S).+"#, "$1 " + hidden),
        // "Type hunter2 in the password field"
        (#"(?i)\b(type|enter|put|use|write)\s+(?!(?:the|my|a)\s+pass)\S.{0,60}?\s+((?:in|into|as|for)\s+(?:the\s+|my\s+)?(?:pass\s?word|pass\s?code|pin)\b)"#, "$1 " + hidden + " $2"),
        (#"\b\d{3}-\d{2}-\d{4}\b"#, hidden),
        // "My pin for the card is 4821", "log in as sam with hunter2".
        (#"(?i)\b(pin|code|cvv|cvc)\b([^.\d]{0,40}?)\b\d[\d\s-]{2,}"#, "$1$2" + hidden),
        (#"(?i)\b((?:log|sign)\s?in\b.{0,60}?\b(?:with|using))\s+(?!(?:my\s+)?(?:google|apple|github|facebook|microsoft|email|chatgpt)\b)\S+"#, "$1 " + hidden),
        (#"(?i)\b(pin|code|token|cvv|cvc|ssn|social security(?: number)?|account number|routing number)\b(\s*(?:is|are|:|=|to|number)?\s*)(?:[\w-]*\d[\w-]*|(?:(?:zero|oh|one|two|three|four|five|six|seven|eight|nine|double|ten|eleven|twelve|\w+teen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)\b[\s,-]*){2,})(?:[\s-]*\d+)*"#, "$1 " + hidden),
        (#"(?is)-----BEGIN .*"#, hidden),
        (#"(?i)\bbearer\s+\S+"#, "bearer " + hidden),
        (#"\b(?:sk|pk|rk|gh[pousr]|github_pat|glpat|xox[abeoprs]|AIza|AKIA|ASIA|ya29|eyJ)[-_.A-Za-z0-9*]{6,}"#, hidden),
        // Card and account numbers.
        (#"\b\d(?:[ -]?\d){11,18}\b"#, hidden),
        // Long tangles of letters and digits are keys more often than words.
        (#"\b(?=[\w+/=.-]*\d)(?=[\w+/=.-]*[A-Za-z])[\w+/=-]{24,}"#, hidden),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func hide(_ text: String, keep: Int = 400) -> String {
        var t = String(text.prefix(4000))
        for (rule, with) in rules { t = rule.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: with) }
        return t.count > keep ? String(t.prefix(keep)) + "…" : t
    }
}

/// Speech about a password, a PIN, a login code or a card number. It may hold one, and so may what is said next.
/// This does not try to tell "my password is" from "I forgot my password": every exception let a password through.
enum SecretTalk {
    static let about = "[hidden, about a password]", after = "[hidden, a password was mentioned just before]"

    private static let link = "(?:is|are|be|was|to|says|reads|ist|lautet|es|será|est|sera|è|é|er|är|on|jest|je)"
    private static let mentions: [NSRegularExpression] = [
        #"\bpass[\s-]?(?:words?|codes?|phrases?|keys?)\b"#,
        #"\b(?:otp|2fa|cvv|cvc|social security|(?:credit |debit |bank )?(?:card|account|routing) numbers?|(?:seed|recovery|secret) phrases?)\b"#,
        #"\b(?:verification|confirmation|authenticat\w+|security|access|log[- ]?in|sign[- ]?in|two[- ]factor|one[- ]time|sms|door|wi-?fi|unlock|secret|backup|recovery|digit|api|private|card|sort|bank)\s+(?:codes?|keys?|tokens?|numbers?)\b"#,
        #"\bpin(?=\W*$|\s*[:=]|\W*\d|\W*(?:codes?|numbers?|is|was|for|should|ist|lautet|est|es|è|é)\b)"#,
        #"\b(?:the|my|your|our|with|use|enter|(?:wants?|needs?|requires?|for)\s+an?|mein|meine|mi|mon|il|mio|meu|mijn|min|mój)\s+(?:[\w-]+\s+)?pin\b(?!\s*board)"#,
        #"\b(?:enter|type|put in|here['’]s|here is|this is)\s+(?:the|my|this|that|a)\s+(?:[\w-]+\s+)?(?:code|token)\b"#,
        #"\b(?:texted|emailed|sent|send me|got|received)\b.{0,30}\bcode\b"#, #"\bcode\b.{0,30}\b(?:texted|emailed|sent|got|received)\b"#,
        #"\bcode from (?:my|the|an?) (?:[\w-]+ )?(?:app|phone|text|e-?mail|message|sms)\b"#,
        #"^\W*my\s+(?:code|token)\W*$"#, #"\b(?:voici|voilà|hier ist|aquí está|aqui está|ecco|hier is) (?:le|mon|der|mein|el|mi|il|o|de|mijn) (?:code|c[oó]digo|codice)\b"#,
        #"\b(?:code|token|combination)\b(?:(?!\b(?:and|what|if|whether|why|how|where|which)\b).){0,40}\b"# + link + #"\W*$"#,
        #"\b"# + Secrets.foreign, Secrets.joined,
        #"\b(?:sicherheits|bestätigungs|zugangs|verifizierungs|freigabe|sms-?)code"#, #"\bcode\s+(?:ist|lautet|est)\b"#, #"\bcode de (?:v[ée]rif|sécurité|confirm|valid)"#,
        #"\bc[oó]digo de (?:verifica|seguridad|segurança|acces|acesso|confirma)"#, #"\bcodice (?:segreto|di (?:verifica|sicurezza|accesso|conferma))"#, #"\b(?:mi|tu|la) clave\b(?! de sol)"#, #"\bkoden\b"#,
        #"\bкод\s+(?:из|подтв|доступ|безоп)"#, "验证码|驗證碼|認証コード|確認コード|인증 ?번호|인증 ?코드|رمز التحقق|رمز الدخول|קוד האימות|सत्यापन कोड|รหัสยืนยัน",
        #"\b(?:codice|c[oó]digo|clave|k[oó]d|kode|код)\b.{0,40}\b"# + link + #"\b"#,
    ].map { try! NSRegularExpression(pattern: "(?i)" + $0) }

    /// Speech is short. Of a very long text, the start and the end are enough.
    static func isAbout(_ text: String) -> Bool {
        let t = (text.count > 1200 ? text.prefix(800) + " " + text.suffix(400) : text[...]).precomposedStringWithCanonicalMapping
        return mentions.contains { $0.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    }
}

/// Writes one request down while it runs. Everything goes through `Secrets` first.
@MainActor
public final class RunRecorder {
    public private(set) var log: RunLog
    public let model: String
    private let changed: (RunLog) -> Void
    /// Only in memory, to take it out of what the AI says at the end.
    private var typed: [String] = []

    /// A password was mentioned. It may come after a pause, so everything heard for a while is hidden.
    private var secretUntil = Date.distantPast
    /// Only in memory. Typed requests come in twice.
    private var written = ""

    /// `after` is the request before this one, whose last words may have been about a password.
    public init(model: String, version: String, after: RunRecorder? = nil, started: Date = Date(), changed: @escaping (RunLog) -> Void) {
        log = RunLog(started: started, version: version)
        if let after { secretUntil = after.secretUntil }
        self.model = model
        self.changed = changed
    }

    private func change(_ edit: (inout RunLog) -> Void) {
        // An ended request stays as it ended.
        guard log.ended == nil else { return }
        edit(&log)
        changed(log)
    }

    /// The sentence that is being spoken. It is written down only when it is complete, because
    /// "type hunter2" does not show yet that a password is coming.
    private var speaking: (at: Date, text: String)?

    public func heard(_ text: String, finished: Bool = true) {
        if !text.isEmpty { speaking = (speaking?.at ?? Date(), text) }
        if finished { change { [self] in writeDown(&$0) } }
    }

    private func writeDown(_ log: inout RunLog) {
        guard let s = speaking else { return }
        speaking = nil
        guard s.text != written else { return }
        written = s.text
        let isNext = max(s.at, log.started) < secretUntil, isAbout = SecretTalk.isAbout(s.text)
        if isAbout { secretUntil = max(Date(), log.started).addingTimeInterval(20) }
        let t = isNext ? SecretTalk.after : isAbout ? SecretTalk.about : Secrets.hide(s.text)
        guard !t.isEmpty, log.heard.last?.text != t, log.heard.count < 60 else { return }
        log.heard.append(.init(at: s.at, text: t))
    }

    public func saw(_ scene: Scene) {
        let app = scene.app, window = Secrets.hide(withoutTyped(scene.window), keep: 120)
        guard log.seen.last.map({ $0.app != app || $0.window != window }) ?? true else { return }
        change { $0.seen.append(.init(at: Date(), app: app, window: window, by: scene.broughtBy?.rawValue)) }
    }

    /// Why Astro stopped reading the last answer.
    public func roundEnded(_ why: String, picture: Bool) {
        change { if !$0.answers.isEmpty { ($0.answers[$0.answers.count - 1].ended, $0.answers[$0.answers.count - 1].picture) = (why, picture) } }
    }

    public func guarded(_ text: String, in scene: Scene) {
        change { $0.guarded = ($0.guarded ?? []) + [.init(at: Date(), text: Secrets.hide(withoutTyped(text)))] }
    }

    public func lacks(_ permissions: [String]) { if !permissions.isEmpty { change { $0.missing = permissions } } }

    public func answered(asked: Date, firstWords: Date?, problem: String? = nil) {
        change {
            $0.answers.append(.init(at: asked, model: model, firstWords: firstWords.map { RunLog.ms(from: asked, to: $0) },
                                    total: RunLog.ms(from: asked, to: Date()), problem: problem.map { Secrets.hide($0) }))
        }
    }

    public func step(_ action: Action, in scene: Scene, began: Date, how: String = "", _ result: RunLog.Result, _ problem: String? = nil) {
        if case .type(let t) = action { typed += t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 2 } }
        let problem = problem.map(withoutTyped)
        change {
            $0.steps.append(.init(at: began, what: withoutTyped(Self.describe(action, in: scene)), place: scene.app.isEmpty ? "macOS" : scene.app, how: how,
                                  milliseconds: RunLog.ms(from: began, to: Date()), result: result, problem: problem.map { Secrets.hide($0) }))
        }
    }

    public func waiting(_ yes: Bool) { change { $0.end = yes ? .waiting : .working } }

    private func withoutTyped(_ s: String) -> String {
        typed.sorted { $0.count > $1.count }.reduce(s) { $0.replacingOccurrences(of: $1, with: "[typed text]", options: .caseInsensitive) }
    }

    public func finish(_ end: RunLog.End, _ text: String = "") {
        let text = withoutTyped(text)
        change {
            writeDown(&$0)
            $0.end = end
            $0.ending = Secrets.hide(text)
            $0.ended = Date()
        }
    }

    /// Typed text is never written down, only how long it was.
    static func describe(_ action: Action, in scene: Scene) -> String {
        if case .type(let t) = action { return "Type \(t.count) characters" }
        return Secrets.hide(Safety.describe(action, in: scene), keep: 160)
    }
}

/// Keeps the logs in a folder of this Mac, one file for each request, for 14 days.
public final class RunStore: @unchecked Sendable {
    public static let days = 14
    private let folder: URL
    private let line = DispatchQueue(label: "astro.logs", qos: .utility)

    public static var home: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Astro/Logs", isDirectory: true)
    }

    public init(folder: URL = RunStore.home) { self.folder = folder }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }

    private static func coder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    public func save(_ log: RunLog) {
        line.async { [self] in
            let files = FileManager.default
            if !files.fileExists(atPath: folder.path) {
                try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                // Backups can leave this Mac, logs do not.
                var f = folder, v = URLResourceValues()
                v.isExcludedFromBackup = true
                try? f.setResourceValues(v)
            }
            guard let data = try? Self.coder().encode(log) else { return }
            let f = file(log.id)
            guard (try? data.write(to: f, options: .atomic)) != nil else { return }
            try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path)
        }
    }

    /// Used before Astro quits, so the last step is not lost.
    public func waitUntilWritten() { line.sync {} }

    /// All logs, the newest first. Old ones are deleted, and one that never ended is closed.
    public func load(now: Date = Date()) -> [RunLog] {
        line.sync {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let oldest = now.addingTimeInterval(-Double(Self.days) * 86_400)
            var logs: [RunLog] = []
            for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where f.pathExtension == "json" {
                guard let d = try? Data(contentsOf: f), var log = try? decoder.decode(RunLog.self, from: d) else {
                    let changed = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                    if changed < oldest { try? FileManager.default.removeItem(at: f) }
                    continue
                }
                if log.started < oldest { try? FileManager.default.removeItem(at: f); continue }
                if log.ended == nil {
                    log.end = .stopped
                    log.ending = "Astro quit before this ended."
                    log.ended = log.steps.last?.at ?? log.started
                }
                logs.append(log)
            }
            return logs.sorted { $0.started > $1.started }
        }
    }

    public func delete(_ ids: [UUID]) {
        line.sync { for id in ids { try? FileManager.default.removeItem(at: file(id)) } }
    }

    public static func export(_ logs: [RunLog]) -> Data { (try? coder().encode(logs)) ?? Data() }
}
