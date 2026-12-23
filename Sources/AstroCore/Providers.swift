import Foundation

public struct Turn: Equatable, Sendable {
    public enum Role: String, Sendable { case user, assistant }
    public let role: Role
    public let text: String
    public init(_ role: Role, _ text: String) {
        self.role = role
        self.text = text
    }
}

/// How long the AI thinks before it acts.
public enum Effort: String, CaseIterable, Sendable {
    case fast = "low", balanced = "medium", smart = "high"
    /// One step more thinking, for when the quick way did not work.
    var more: Effort { self == .fast ? .balanced : .smart }
}

/// One question to an AI. The picture goes with the last turn.
public struct BrainRequest: Sendable {
    public var system: String
    public var turns: [Turn]
    public var image: Data?
    public var effort = Effort.fast
    public init(system: String, turns: [Turn], image: Data? = nil) {
        self.system = system
        self.turns = turns
        self.image = image
    }
}

/// Any AI that can answer in text, piece by piece.
public protocol Brain: Sendable {
    func answer(_ request: BrainRequest) -> AsyncThrowingStream<String, Error>
}

public struct BrainError: LocalizedError, Equatable, Sendable {
    public let message: String
    /// It may well work a moment later.
    public let passing: Bool
    public init(_ message: String, passing: Bool = false) { (self.message, self.passing) = (message, passing) }
    public static func passes(_ e: Error) -> Bool { (e as? BrainError)?.passing ?? (e is URLError && (e as? URLError)?.code != .cancelled) }
    public var errorDescription: String? { message }
}

/// An AI service the user can connect.
public struct Provider: Identifiable, Equatable, Sendable {
    public enum Wire: String, Sendable { case openAI, anthropic, gemini, codex }
    public let id: String
    public let name: String
    public let wire: Wire
    public let baseURL: String
    public let needsKey: Bool
    /// Empty when the user should pick from the service's own list.
    public let defaultModel: String

    /// The name without what is in brackets.
    public var shortName: String { name.components(separatedBy: " (")[0] }

    public static let all: [Provider] = [
        .init(id: "chatgpt", name: "ChatGPT plan (through Codex)", wire: .codex, baseURL: "", needsKey: false, defaultModel: ""),
        .init(id: "openai", name: "OpenAI", wire: .openAI, baseURL: "https://api.openai.com/v1", needsKey: true, defaultModel: "gpt-6-luna"),
        .init(id: "claude", name: "Claude", wire: .anthropic, baseURL: "https://api.anthropic.com/v1", needsKey: true, defaultModel: "claude-opus-5-6"),
        .init(id: "gemini", name: "Gemini", wire: .gemini, baseURL: "https://generativelanguage.googleapis.com/v1beta", needsKey: true, defaultModel: ""),
        .init(id: "openrouter", name: "OpenRouter", wire: .openAI, baseURL: "https://openrouter.ai/api/v1", needsKey: true, defaultModel: ""),
        .init(id: "ollama", name: "On this Mac (Ollama)", wire: .openAI, baseURL: "http://localhost:11434/v1", needsKey: false, defaultModel: ""),
        .init(id: "custom", name: "Another service", wire: .openAI, baseURL: "", needsKey: false, defaultModel: ""),
    ]
    /// The name a key is kept under. The user's own service has an address they can edit, and a key
    /// entered for one address must never go to another. Nil while there is no valid address.
    public func keyName(address: String) -> String? {
        guard id == "custom" else { return id }
        guard let u = URL(string: HTTPBrain(wire: wire, baseURL: address, model: "", key: "").baseURL), let scheme = u.scheme?.lowercased(), let host = u.host?.lowercased(), !host.isEmpty else { return nil }
        return "custom " + scheme + "://" + host + (u.port.map { ":\($0)" } ?? "")
    }
    public static func named(_ id: String) -> Provider { all.first { $0.id == id } ?? all[0] }
}

/// Tells how a connection does: how long the first words took, or what went wrong.
public struct WatchedBrain: Brain {
    let brain: Brain
    let result: @Sendable (Result<Duration, Error>) -> Void
    public init(_ brain: Brain, result: @escaping @Sendable (Result<Duration, Error>) -> Void) {
        self.brain = brain
        self.result = result
    }

    public func answer(_ q: BrainRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                let start = ContinuousClock.now
                var first = true
                do {
                    for try await piece in brain.answer(q) {
                        if first { result(.success(ContinuousClock.now - start)); first = false }
                        out.yield(piece)
                    }
                    if first, !Task.isCancelled { result(.failure(BrainError("The AI gave an empty answer."))) }
                    out.finish()
                } catch {
                    if !Task.isCancelled { result(.failure(error)) }
                    out.finish(throwing: error)
                }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
}

/// A service said no, before any words came.
struct Refusal: Error {
    /// The HTTP status, or 0 when the answer came but was not one Astro can read.
    let status: Int
    /// The service's own words, for the user.
    let said: String
    /// Everything it named, in lowercase, to find out what it did not like.
    let hints: String

    init(status: Int, said: String = "", hints: String = "") { (self.status, self.said, self.hints) = (status, said, hints) }

    /// Only the service's message is read. Some services send the whole question back, and that holds the screen.
    init(status: Int, body: String) {
        let raw = try? JSONSerialization.jsonObject(with: Data(body.utf8))
        if let o = raw as? [String: Any] ?? (raw as? [[String: Any]])?.first { self.init(status: status, answer: o); return }
        let plain = body.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(status: status, hints: plain.hasPrefix("<") ? "" : String(plain.prefix(300)).lowercased())
    }

    init(status: Int, answer o: [String: Any]) {
        var said = "", more: [String] = []
        if let e = o["error"] as? [String: Any] {
            said = e["message"] as? String ?? ""
            more = ["param", "code", "type", "status"].compactMap { e[$0] as? String }
            // OpenRouter passes on what the service behind it said.
            if let behind = (e["metadata"] as? [String: Any])?["raw"] as? String { more.append(String(behind.prefix(500))) }
        } else if let e = o["error"] as? String { said = e } else if let m = o["message"] as? String { said = m } else if let d = o["detail"] as? String { said = d }
        for d in o["detail"] as? [[String: Any]] ?? [] {
            if said.isEmpty { said = d["msg"] as? String ?? "" }
            more += (d["loc"] as? [Any] ?? []).compactMap { $0 as? String } + [d["msg"] as? String ?? ""]
        }
        self.init(status: status, said: String(said.prefix(200)), hints: ([String(said.prefix(1000))] + more).joined(separator: " ").lowercased())
    }

    /// An error that came inside an answer. Nil when there is none.
    init?(inside o: [String: Any]) {
        guard o["error"] is [String: Any] || o["error"] is String else { return nil }
        let e = o["error"] as? [String: Any]
        let kind = [e?["type"] as? String, e?["code"] as? String, e?["status"] as? String].compactMap { $0 }.joined(separator: " ").lowercased()
        let kinds = [("overloaded", 529), ("rate_limit", 429), ("exhausted", 429), ("unavailable", 503), ("server_error", 500), ("api_error", 500), ("timeout", 408),
                     ("authentication", 401), ("permission", 403), ("not_found", 404), ("invalid_request", 400), ("invalid_argument", 400)]
        var status = (e?["code"] as? NSNumber)?.intValue ?? 0
        if !(400..<600).contains(status) { status = kinds.first { kind.contains($0.0) }?.1 ?? 0 }
        self.init(status: status, answer: o)
    }

    func has(_ words: [String]) -> Bool { words.contains { hints.contains($0) } }
    var isAboutKey: Bool { status == 401 || status == 403 || (status == 400 && has(["api key not valid", "api_key_invalid", "invalid api key", "incorrect api key"])) }
    /// Leaving out a setting would not help.
    var isAboutSomethingElse: Bool {
        isAboutKey || has(["credit", "billing", "quota", "context length", "context_length", "context window", "maximum context", "prompt is too long"])
    }
}

/// Keeps questions and keys at the address the user entered.
private final class Gate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let from = task.originalRequest?.url, to = request.url
        let same = from?.host != nil && from?.host?.lowercased() == to?.host?.lowercased() && from?.scheme == to?.scheme && from?.port == to?.port
        completionHandler(same ? request : nil)
    }
}

/// Speaks to the services over HTTPS (or to this Mac over HTTP), in the format each one knows.
public struct HTTPBrain: Brain {
    public let wire: Provider.Wire
    public let baseURL: String
    public let model: String
    let key: String
    private(set) var store: CapabilityStore
    /// The format that the end of the entered address belongs to.
    private let hint: Capabilities.Format?

    public init(wire: Provider.Wire, baseURL: String, model: String, key: String, store: CapabilityStore = .shared) {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        // Many services show the whole address of one question.
        var hint: Capabilities.Format?
        let ends: [(String, Capabilities.Format)] = [("/chat/completions", .openAIChat), ("/responses", .openAIResponses), ("/messages", .claude)]
        for (end, format) in ends where base.hasSuffix(end) {
            base = String(base.dropLast(end.count))
            hint = format
        }
        if !base.isEmpty, !base.contains("://") {
            base = (Self.locals.contains { base == $0 || base.hasPrefix($0 + ":") || base.hasPrefix($0 + "/") } ? "http://" : "https://") + base
        }
        self.wire = wire
        self.baseURL = base
        self.model = model
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.store = store
        self.hint = hint
    }

    /// The same AI with another memory.
    func with(_ store: CapabilityStore) -> HTTPBrain {
        var b = self
        b.store = store
        return b
    }

    // MARK: - What is known

    private static let locals = ["localhost", "127.0.0.1", "::1", "[::1]"]
    private var usualFormat: Capabilities.Format {
        switch wire {
        case .openAI, .codex: return .openAIChat
        case .anthropic: return .claude
        case .gemini: return .gemini
        }
    }
    /// What Astro knows about this AI, or what is usual.
    public var known: Capabilities { store.get(address: baseURL, model: model) ?? fresh }
    /// The start for an AI nobody has asked yet.
    var fresh: Capabilities { Capabilities(format: usualFormat) }
    func remember(_ c: Capabilities) { store.remember(c, address: baseURL, model: model) }
    /// Forgets what this AI can do, so it is found out again.
    public func forget() { store.forget(address: baseURL, model: model) }

    /// An address the user entered, whose format nobody told.
    var isOwnAddress: Bool { wire == .openAI && !Provider.all.contains { $0.baseURL == baseURL } }

    /// The format in which this AI offers its own computer use, nil when it is not known to.
    func nativeFormat(_ can: Capabilities) -> Capabilities.Format? {
        switch can.format {
        case .claude: return ClaudeFormat.hasNative(model: model) ? .claude : nil
        case .gemini: return GeminiFormat.hasNative(model: model) ? .gemini : nil
        case .openAIResponses: return OpenAIResponsesFormat.hasNative(model: model) ? .openAIResponses : nil
        case .openAIChat:
            // OpenAI has it only in the other format.
            return URL(string: baseURL)?.host == "api.openai.com" && OpenAIResponsesFormat.hasNative(model: model) ? .openAIResponses : nil
        }
    }

    // MARK: - The question

    static func url(_ text: String) throws -> URL {
        guard let u = URL(string: text), let host = u.host, let scheme = u.scheme else { throw BrainError("That address is not valid.") }
        // Screens and keys never travel unencrypted, except inside this Mac.
        guard scheme == "https" || (scheme == "http" && locals.contains(host)) else { throw BrainError("Use an https address.") }
        guard u.user == nil, u.password == nil else { throw BrainError("Put the key in its own field, not in the address.") }
        return u
    }

    /// `quick` also says how long to think. Services that do not know the
    /// setting refuse it, and are asked again without.
    public func request(for q: BrainRequest, quick: Bool) throws -> URLRequest {
        var can = known
        if !quick { can.thinking = .none }
        return try request(q, can, Self.drive(q, can))
    }

    /// The service's own computer use needs a picture to point at.
    private static func drive(_ q: BrainRequest, _ can: Capabilities) -> DriveMode {
        q.image == nil || can.pictures == false ? .lines : can.drive ?? .lines
    }

    private func request(_ q: BrainRequest, _ can: Capabilities, _ drive: DriveMode) throws -> URLRequest {
        guard !baseURL.contains("?"), !baseURL.contains("#") else { throw BrainError("Enter the address without “?” or “#” and what follows.") }
        let format = can.format.speaker
        let url = try Self.url((can.base ?? baseURL) + format.path(model: model, streams: can.streams))
        // An AI on this Mac may have to load first.
        var r = URLRequest(url: url, timeoutInterval: url.scheme == "http" ? 120 : 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in format.headers(key: key) { r.setValue(value, forHTTPHeaderField: name) }
        // In a fixed order, so that a service finds what it has kept from the last question.
        r.httpBody = try JSONSerialization.data(withJSONObject: format.body(for: q, model: model, drive: drive, thinking: can.thinking, streams: can.streams), options: [.sortedKeys])
        return r
    }

    /// The words in one line of a streamed answer, nil when it has none.
    public func words(inLine line: String) throws -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", let o = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else { return nil }
        if let no = Refusal(inside: o) { throw explain(no) }
        var reader = usualFormat.speaker.reader(drive: .lines, picture: nil)
        return try reader.read(event: o)
    }

    // MARK: - When it says no

    static func explain(status: Int, body: String) -> BrainError { explain(Refusal(status: status, body: body)) }

    private static func explain(_ no: Refusal) -> BrainError {
        let said = no.said.isEmpty ? "" : ": " + no.said
        if no.isAboutKey { return BrainError("The AI service did not accept the key" + said) }
        switch no.status {
        case 0: return BrainError(no.said.isEmpty ? "That address did not answer like an AI service." : "The AI service reported an error" + said)
        case 300..<400: return BrainError("That address sends Astro on to another one. Enter the address it ends at.")
        case 404: return BrainError("The AI service does not know this model" + said)
        case 429: return BrainError("The AI service is busy, or you reached a limit" + said, passing: true)
        default: return BrainError("The AI service answered with error \(no.status)" + said, passing: no.status >= 500 || no.status == 408)
        }
    }

    /// Some services repeat the key they refuse.
    private func explain(_ no: Refusal) -> BrainError {
        let e = Self.explain(no)
        return key.isEmpty ? e : BrainError(e.message.replacingOccurrences(of: key, with: "…"), passing: e.passing)
    }

    /// Something to leave out or to do in another way.
    private enum Change {
        case noThinking, noPicture, noStream, ownLines, otherFormat
        func apply(to c: inout Capabilities) {
            switch self {
            case .noThinking: c.thinking = .none
            case .noPicture: (c.pictures, c.drive) = (false, .lines)
            case .noStream: c.streams = false
            case .ownLines: (c.native, c.drive) = (false, .lines)
            case .otherFormat: c.format = .openAIResponses
            }
        }
    }

    /// What the service named. Nil when that is nothing Astro can change. Only what is `lasting` is remembered.
    private static func change(_ can: Capabilities, after no: Refusal, picture: Bool) -> (what: Change, lasting: Bool)? {
        // Ollama says it like this about an AI without eyes, and calls it its own error.
        if no.status == 500, picture, no.has(["image input"]) { return (.noPicture, false) }
        guard [400, 404, 415, 422].contains(no.status), !no.isAboutSomethingElse else { return nil }
        if can.format == .openAIChat, no.has(["v1/responses"]) { return (.otherFormat, true) }
        if can.drive == .native, picture, no.has(["computer"]) { return (.ownLines, true) }
        if no.status == 404 { return picture && no.has(["image input"]) ? (.noPicture, true) : nil }
        if can.thinking != .none, no.has(["reasoning", "effort", "thinking", "output_config"]) { return (.noThinking, true) }
        if picture, no.status == 415 || no.has(["image", "vision", "multimodal", "multi-modal", "picture"]) {
            // This one picture was the trouble, not pictures as such.
            return (.noPicture, !no.has(["too large", "too big", "exceed", "image size", "dimension", "base64", "process", "decode", "corrupt", "invalid image"]))
        }
        if can.streams, no.hints.range(of: #"\bstream"#, options: .regularExpression) != nil { return (.noStream, true) }
        if can.drive == .native, picture, no.has(["tool", "beta"]) { return (.ownLines, true) }
        return nil
    }

    // MARK: - The answer

    /// One session for all questions, so connections stay open. It writes nothing to the disk.
    private static let session = URLSession(configuration: .ephemeral, delegate: gate, delegateQueue: nil)
    private static let gate = Gate()

    private static let noPicture = "\n\nThere is no picture, because you cannot get one. Work only from the controls and the text above, and do not use click."

    public func answer(_ q: BrainRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                do {
                    try await ask(q, out)
                    out.finish()
                } catch let no as Refusal { out.finish(throwing: explain(no)) } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    /// Asks, and asks again without what was refused. That is remembered as soon as the answer proves it right.
    private func ask(_ q: BrainRequest, _ out: AsyncThrowingStream<String, Error>.Continuation) async throws {
        guard !model.isEmpty else { throw BrainError("Pick a model in Settings first.") }
        let start = store.get(address: baseURL, model: model)
        var now = start ?? fresh, keep = now
        var isSearched = !isOwnAddress || start != nil
        // Without a word about the reason, one thing after the other is left out.
        var guesses: [[Change]]?
        var before = (now: now, keep: keep)
        for _ in 0..<8 {
            do {
                // Nothing new is not written again, because a test may have found out more in the meantime.
                try await once(q, now, keep == start ? nil : keep, out)
                return
            } catch let no as Refusal {
                let picture = q.image != nil && now.pictures != false
                if let c = Self.change(now, after: no, picture: picture) {
                    c.what.apply(to: &now)
                    if c.lasting { c.what.apply(to: &keep) }
                    guesses = nil
                    continue
                }
                if !isSearched, [0, 404, 405].contains(no.status) {
                    isSearched = true
                    now = try await discover()
                    keep = now
                    guesses = nil
                    continue
                }
                guard no.status == 400 || no.status == 422, !no.isAboutSomethingElse else { throw no }
                if guesses == nil {
                    before = (now, keep)
                    let thinks = now.thinking != .none, native = Self.drive(q, now) == .native
                    var ways: [[Change]] = []
                    if thinks { ways.append([.noThinking]) }
                    if native { ways.append([.ownLines]) }
                    if thinks, native { ways.append([.noThinking, .ownLines]) }
                    guesses = ways
                }
                guard var left = guesses, !left.isEmpty else { throw no }
                let guess = left.removeFirst()
                guesses = left
                (now, keep) = (before.now, before.keep)
                for c in guess {
                    c.apply(to: &now)
                    c.apply(to: &keep)
                }
            }
        }
        throw BrainError("The AI service refused every way Astro asked.")
    }

    /// Sends one question. Throws a `Refusal` when the service says no.
    private func open(_ q: BrainRequest, _ can: Capabilities, _ drive: DriveMode) async throws -> URLSession.AsyncBytes {
        let (bytes, response) = try await Self.session.bytes(for: try request(q, can, drive), delegate: Self.gate)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return bytes }
        var body: [UInt8] = []
        for try await b in bytes {
            body.append(b)
            if body.count > 60_000 { bytes.task.cancel(); break }
        }
        throw Refusal(status: status, body: String(decoding: body, as: UTF8.self))
    }

    /// One question and its answer. `keep` is remembered once words come. After that nothing is a `Refusal` any more.
    private func once(_ question: BrainRequest, _ can: Capabilities, _ keep: Capabilities?, _ out: AsyncThrowingStream<String, Error>.Continuation) async throws {
        var q = question
        let drive = Self.drive(q, can)
        if can.pictures == false, q.image != nil {
            q.image = nil
            if let last = q.turns.popLast() { q.turns.append(Turn(last.role, last.text + Self.noPicture)) }
        }
        let bytes = try await open(q, can, drive)
        defer { bytes.task.cancel() }
        var reader = can.format.speaker.reader(drive: drive, picture: q.image.flatMap { PictureSize(of: $0) })
        var cleaner = AnswerCleaner(), spoke = false
        func pass(_ words: String?) {
            guard let words, !words.isEmpty else { return }
            let clean = drive == .lines ? cleaner.add(words) : words
            guard !clean.isEmpty else { return }
            if !spoke { spoke = true; if let keep { remember(keep) } }
            out.yield(clean)
        }
        func check(_ o: [String: Any]) throws {
            guard let no = Refusal(inside: o) else { return }
            if spoke { throw explain(no) }
            throw no
        }
        var lines = EventLines()
        for try await b in bytes {
            guard let o = lines.add(b) else { continue }
            try check(o)
            pass(try reader.read(event: o))
        }
        if let o = lines.end() {
            try check(o)
            pass(try reader.read(event: o))
        }
        if !lines.streamed {
            // The whole answer came at once, whatever was asked.
            let raw = try? JSONSerialization.jsonObject(with: Data(lines.plain))
            if let o = raw as? [String: Any] {
                try check(o)
                guard Self.speaks(can.format, o) else { throw Refusal(status: 0) }
                pass(try reader.read(whole: o))
            } else if let all = raw as? [[String: Any]] {
                for o in all {
                    try check(o)
                    pass(try reader.read(event: o))
                }
            } else if !lines.plain.isEmpty { throw Refusal(status: 0) }
        }
        pass(try reader.end())
        if drive == .lines {
            let rest = cleaner.end()
            if !rest.isEmpty { spoke = true; out.yield(rest) }
        }
        if let keep { remember(keep) }
    }

    // MARK: - Another service

    /// Whether an answer, or one event of it, is written in this format.
    static func speaks(_ format: Capabilities.Format, _ o: [String: Any]) -> Bool {
        let type = o["type"] as? String ?? ""
        switch format {
        case .openAIChat: return o["choices"] is [Any]
        case .openAIResponses: return type.hasPrefix("response.") || o["object"] as? String == "response"
        case .claude: return type == "message" || type == "message_start" || type.hasPrefix("content_block_")
        case .gemini: return o["candidates"] is [Any] || o["promptFeedback"] is [String: Any]
        }
    }

    /// The formats and addresses to try, the likely ones first. The host is always the one the user entered.
    var candidates: [(format: Capabilities.Format, base: String)] {
        var formats: [Capabilities.Format] = [.openAIChat, .openAIResponses, .claude]
        let address = baseURL.lowercased()
        if let first = hint ?? (address.contains("anthropic") || address.contains("claude") ? .claude : nil) {
            formats = [first] + formats.filter { $0 != first }
        }
        let bases: [String]
        if baseURL.hasSuffix("/v1") { bases = [baseURL, String(baseURL.dropLast(3))] } else if (URL(string: baseURL)?.path ?? "").isEmpty { bases = [baseURL + "/v1", baseURL] } else { bases = [baseURL, baseURL + "/v1"] }
        return bases.flatMap { base in formats.map { (format: $0, base: base) } }
    }

    /// Finds out with a tiny question which format the service speaks, and remembers it.
    @discardableResult
    public func discover() async throws -> Capabilities {
        guard !model.isEmpty else { throw BrainError("Pick a model in Settings first.") }
        let q = BrainRequest(system: "Reply with the word OK.", turns: [Turn(.user, "OK?")])
        var left = candidates, refusals: [Refusal] = []
        while !left.isEmpty {
            let (format, base) = left.removeFirst()
            for streams in [true, false] {
                var can = Capabilities(format: format, base: base == baseURL ? nil : base, thinking: .none, streams: streams)
                do {
                    if try await answers(q, can) {
                        can.thinking = .effort
                        remember(can)
                        return can
                    }
                    refusals.append(Refusal(status: 0))
                } catch let no as Refusal {
                    refusals.append(no)
                    // The right format, but not as a stream.
                    if streams, no.status == 400 || no.status == 422, no.hints.range(of: #"\bstream"#, options: .regularExpression) != nil { continue }
                    if no.status == 401 || no.status == 403 {
                        // Claude's format has the key in another place, and its services say so in their own way.
                        let claudes = left.filter { $0.format == .claude && $0.base == base }
                        guard format != .claude, no.hints.contains("x-api-key"), !claudes.isEmpty else { throw explain(no) }
                        left = claudes
                    } else if no.isAboutKey || no.status == 408 || no.status == 429 || (no.status >= 500 && no.status != 501) { throw explain(no) }
                }
                break
            }
        }
        // The most telling reason of all.
        let telling: [(Refusal) -> Bool] = [
            { $0.status == 400 || $0.status == 422 },
            { $0.status == 404 && $0.hints.contains("model") },
            { $0.status >= 300 && $0.status < 400 },
            { $0.status == 0 && !$0.said.isEmpty },
        ]
        for tells in telling {
            if let why = refusals.first(where: tells) { throw explain(why) }
        }
        throw BrainError("That address did not answer in a format Astro knows. Check the address and the model.")
    }

    /// Whether the service answers in this format. It does not wait for the end of the answer.
    private func answers(_ q: BrainRequest, _ can: Capabilities) async throws -> Bool {
        let bytes = try await open(q, can, .lines)
        defer { bytes.task.cancel() }
        var lines = EventLines()
        for try await b in bytes {
            guard let o = lines.add(b) else { continue }
            if let no = Refusal(inside: o) { throw no }
            if Self.speaks(can.format, o) { return true }
        }
        // The last line comes first, because it may belong to the whole.
        let last = lines.end()
        guard let whole = last ?? ((try? JSONSerialization.jsonObject(with: Data(lines.plain))) as? [String: Any]) else { return false }
        if let no = Refusal(inside: whole) { throw no }
        return Self.speaks(can.format, whole)
    }

    // MARK: - The connection

    /// Opens the connection early, so the first request does not wait for it.
    public func warmUp() { Task { _ = try? await models() } }

    /// The models this key can use, from the service itself.
    public func models() async throws -> [String] {
        let can = known
        var bases = [can.base ?? baseURL]
        // Before a model is picked nobody knows yet whether "/v1" belongs to the address.
        if isOwnAddress, can.base == nil, !baseURL.hasSuffix("/v1") { bases.append(baseURL + "/v1") }
        var headers = can.format.speaker.headers(key: key)
        if isOwnAddress, candidates.first?.format == .claude { headers = ClaudeFormat().headers(key: key) }
        var last = Refusal(status: 0)
        for base in bases {
            var r = URLRequest(url: try Self.url(base + "/models"), timeoutInterval: 20)
            for (name, value) in headers { r.setValue(value, forHTTPHeaderField: name) }
            let (data, response) = try await Self.session.data(for: r, delegate: Self.gate)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let names = Self.modelNames(data)
            if status == 200, !names.isEmpty || base == bases.last { return names }
            last = Refusal(status: status, body: String(decoding: data, as: UTF8.self))
            guard [0, 200, 404, 405].contains(status) else { break }
        }
        throw explain(last)
    }

    public static func modelNames(_ data: Data) -> [String] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let listed = (o["data"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
            ?? (o["models"] as? [[String: Any]])?.compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
        return (listed ?? []).sorted()
    }
}

/// Puts the bytes of an answer together to events. Only a real line break ends a line,
/// because an answer may hold the other characters that count as one.
struct EventLines {
    private var line: [UInt8] = []
    /// An event was read, so this is a stream.
    private(set) var streamed = false
    /// What came outside of events, such as a whole answer in one piece.
    private(set) var plain: [UInt8] = []
    private static let limit = 8_000_000

    mutating func add(_ b: UInt8) -> [String: Any]? {
        guard b == 10 else {
            if line.count < Self.limit { line.append(b) }
            return nil
        }
        return end()
    }

    /// The last line may come without a line break.
    mutating func end() -> [String: Any]? {
        defer { line.removeAll(keepingCapacity: true) }
        if line.last == 13 { line.removeLast() }
        guard !line.isEmpty else { return nil }
        guard line.starts(with: Array("data:".utf8)) else {
            let isPlain = !["event:", "id:", "retry:", ":"].contains { line.starts(with: Array($0.utf8)) }
            if isPlain, !streamed, plain.count + line.count < Self.limit { plain += line + [10] }
            return nil
        }
        streamed = true
        return (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5)))) as? [String: Any]
    }
}
