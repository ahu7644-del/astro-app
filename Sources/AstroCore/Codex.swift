#if os(macOS)
import Foundation

/// Uses the user's own ChatGPT plan through OpenAI's Codex tool, which holds
/// the sign-in. Astro never sees it. Codex runs with a settings folder of
/// Astro's own, so instructions and add-ons that the user made for Codex
/// neither reach Astro nor change. One Codex process stays open, so an
/// answer starts at once and arrives word by word.
public final class CodexBrain: Brain {
    public let model: String
    private let line: CodexLine

    public init(model: String, tool: URL? = CodexBrain.find(), home: URL = CodexBrain.home) {
        self.model = model
        line = CodexLine(tool: tool, home: home)
    }

    public static var home: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Astro/Codex", isDirectory: true)
    }

    public func isSignedIn() async throws -> Bool { try await line.signedIn() }

    /// Starts OpenAI's own sign-in. `show` opens its page in the browser. Returns when the user is done there.
    public func signIn(show: @escaping @Sendable (URL) -> Void) async throws {
        let start = try await line.call("account/login/start", ["type": "chatgpt"])
        guard let id = start["loginId"] as? String, let text = start["authUrl"] as? String, let url = URL(string: text),
              url.scheme == "https", let host = url.host, ["openai.com", "chatgpt.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { throw BrainError("Codex did not offer a sign-in page.") }
        show(url)
        defer { if Task.isCancelled { Task { [line] in _ = try? await line.call("account/login/cancel", ["loginId": id]) } } }
        for _ in 0..<600 {
            if let end = await line.loginEnd(id) {
                if let why = end { throw BrainError("The sign-in did not work: " + why) }
                return
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw BrainError("The sign-in took too long. Try again.")
    }

    public func signOut() async throws { _ = try await line.call("account/logout", [:]) }

    deinit { Task { [line] in await line.close() } }

    public static func find() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", home + "/.local/bin/codex", home + "/.npm-global/bin/codex",
                "/Applications/Codex.app/Contents/Resources/codex", "/Applications/ChatGPT.app/Contents/Resources/codex"]
            .first(where: FileManager.default.isExecutableFile(atPath:)).map(URL.init(fileURLWithPath:))
    }

    /// Opens Codex before the first request needs it.
    public func warmUp() { Task { try? await line.open() } }

    /// The models of this plan, the usual one first.
    public func models() async throws -> [String] {
        let list = try await line.call("model/list", [:])["data"] as? [[String: Any]] ?? []
        let usual = list.filter { $0["isDefault"] as? Bool == true }, others = list.filter { $0["isDefault"] as? Bool != true }
        return (usual + others).compactMap { $0["model"] as? String }
    }

    /// The model that answers when the user picked none.
    public func usualModel() async -> String {
        guard (try? await line.open()) != nil else { return "" }
        return await line.usualModel()
    }

    public func answer(_ q: BrainRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let race = Race()
            let picture = q.image.map { _ in FileManager.default.temporaryDirectory.appendingPathComponent("astro-\(UUID().uuidString).jpg") }
            /// Asks once. The try whose first words come first gives the whole answer, the other one is dropped.
            @Sendable func ask(again: Bool) {
                let me = race.enter()
                race.set(me, Task {
                    do {
                        let began = Date()
                        let (id, words) = try await line.ask(q, model: model, picture: picture, again: again)
                        for try await piece in words {
                            guard race.wins(me) else { return }
                            if race.isFirst() { await line.keep(id, seconds: Date().timeIntervalSince(began)) }
                            out.yield(piece)
                        }
                        if !Task.isCancelled, race.wins(me) { out.finish() }
                    } catch {
                        // While another try is under way, there is still hope.
                        if race.fails(me) { out.finish(throwing: error) }
                    }
                })
            }
            let clock = Task {
                if let picture, let image = q.image,
                   !FileManager.default.createFile(atPath: picture.path, contents: image, attributes: [.posixPermissions: 0o600]) {
                    out.finish(throwing: BrainError("The picture for Codex could not be saved."))
                    return
                }
                try Task.checkCancellation()
                ask(again: false)
                // Now and then an answer never begins, or Codex waits long for its connection. A second try is quicker than waiting.
                let patience = await line.patience(model, q.effort)
                try await Task.sleep(for: .seconds(patience))
                if race.isOpen { ask(again: true) }
                let start = switch q.effort { case .fast: 20.0; case .balanced: 40.0; case .smart: 75.0 }
                try await Task.sleep(for: .seconds(start - patience))
                if race.isUndecided { out.finish(throwing: BrainError("The AI did not begin to answer.", passing: true)); return }
                try await Task.sleep(for: .seconds(90 - start))
                out.finish(throwing: BrainError("Codex took too long to answer."))
            }
            out.onTermination = { _ in
                clock.cancel()
                race.end()
                if let picture { try? FileManager.default.removeItem(at: picture) }
            }
        }
    }
}

/// Which of the tries for one question gives the answer.
private final class Race: @unchecked Sendable {
    private let lock = NSLock()
    private var tries: [Int: Task<Void, Never>] = [:]
    private var running: Set<Int> = []
    private var count = 0
    private var winner: Int?
    private var told = false, over = false

    /// Nobody has words yet, and the question is not dropped or answered.
    var isOpen: Bool { lock.withLock { winner == nil && !over && !running.isEmpty } }
    var isUndecided: Bool { lock.withLock { winner == nil } }
    func enter() -> Int { lock.withLock { count += 1; running.insert(count); return count } }
    func set(_ n: Int, _ task: Task<Void, Never>) {
        let late = lock.withLock { tries[n] = task; return over || (winner != nil && winner != n) }
        if late { task.cancel() }
    }
    func wins(_ n: Int) -> Bool {
        let (mine, others) = lock.withLock { () -> (Bool, [Task<Void, Never>]) in
            guard winner == nil, !over else { return (winner == n && !over, []) }
            winner = n
            return (true, tries.filter { $0.key != n }.map(\.value))
        }
        others.forEach { $0.cancel() }
        return mine
    }
    /// True once, for the first words.
    func isFirst() -> Bool { lock.withLock { defer { told = true }; return !told } }
    /// True when no other try can still give the answer.
    func fails(_ n: Int) -> Bool { lock.withLock { running.remove(n); return winner == n || (winner == nil && running.isEmpty) } }
    func end() { lock.withLock { over = true; return Array(tries.values) }.forEach { $0.cancel() } }
}

/// How long to wait for the first words before asking a second time: longer than usual for this AI, so it stays rare.
struct Patience {
    private var recent: [Double] = []
    mutating func add(_ seconds: Double) { recent = (recent + [seconds]).suffix(9) }
    func seconds(_ effort: Effort) -> Double {
        let (first, most) = switch effort { case .fast: (5.0, 10.0); case .balanced: (12.0, 20.0); case .smart: (25.0, 40.0) }
        guard recent.count >= 3 else { return first }
        return min(max(2.2 * recent.sorted()[recent.count / 2], 3.5), most)
    }
}

/// The conversation with one open `codex app-server` process: one JSON message per line.
actor CodexLine {
    private let tool: URL?
    private let home: URL
    private var process: Process?
    private var input: FileHandle?
    private var opening: Task<Void, Error>?
    private var lastID = 0
    private var waiting: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var answers: [String: AsyncThrowingStream<String, Error>.Continuation] = [:]
    /// Conversations whose answer is still being written, with the answer's id once Codex has told it.
    private var writing: [String: String] = [:]
    private var merging: [String: AnswerPieces] = [:]
    /// The conversation of the running request. Going on with it is much quicker than a new one for each question.
    private var talk: Talk?
    /// Conversations that were asked and have not given words yet.
    private var hopes: [String: Talk] = [:]
    private var usualWait: [String: Patience] = [:]
    /// Settings for each question, so that Codex only answers.
    private var quiet: [String: Any] = [:]
    /// Sign-ins that ended, with what went wrong, if anything did.
    private var logins: [String: String?] = [:]
    /// The model used when the user picked none.
    private var usual: String?

    /// Codex waits up to 15 s for its live connection before it takes the slower way. That limit can only be
    /// changed for a service entered by hand, so this enters OpenAI once more, with the same sign-in.
    private static let connection = ["name=\"OpenAI\"", "wire_api=\"responses\"", "requires_openai_auth=true", "supports_websockets=true", "websocket_connect_timeout_ms=1500"]
        .reduce(into: ["-c", "model_provider=\"astro\""]) { $0 += ["-c", "model_providers.astro." + $1] }
    /// Off until it has been timed: `defaults write app.astro.mac codex.waitsLess -bool true`.
    private static var waitsLess: Bool { UserDefaults.standard.bool(forKey: "codex.waitsLess") }

    /// Quick in our own timing with short requests. Used only where the plan offers it.
    private static let quick = "gpt-6.1-terra"

    init(tool: URL?, home: URL, longestWait: Double = 30) {
        self.longestWait = longestWait
        self.tool = tool
        self.home = home
    }

    func open() async throws {
        if let opening { return try await opening.value }
        let task = Task { try await start() }
        opening = task
        do { try await task.value } catch {
            close()
            throw error
        }
    }

    private func start() async throws {
        guard let tool else { throw BrainError("Codex is not installed. Install it and sign in, or use an API key.") }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // The sign-in belongs in the Mac's Keychain, not in a file.
        try Data("cli_auth_credentials_store = \"keyring\"\n".utf8).write(to: home.appendingPathComponent("config.toml"), options: .atomic)
        let p = Process(), toCodex = Pipe(), fromCodex = Pipe()
        p.executableURL = tool
        p.arguments = ["app-server"] + (Self.waitsLess ? Self.connection : [])
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        // An npm install of Codex needs to find node beside it.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = tool.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["CODEX_HOME"] = home.path
        env["OPENAI_API_KEY"] = nil
        p.environment = env
        p.standardInput = toCodex
        p.standardOutput = fromCodex
        p.standardError = FileHandle.nullDevice
        // One reader keeps the pieces in order.
        let (chunks, more) = AsyncStream<Data>.makeStream()
        fromCodex.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty {
                h.readabilityHandler = nil
                more.finish()
            } else { more.yield(d) }
        }
        try p.run()
        process = p
        input = toCodex.fileHandleForWriting
        // Otherwise macOS ends Astro when it writes to a Codex that is gone.
        _ = fcntl(toCodex.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        Task { [weak self] in
            var buffer = Data()
            for await d in chunks {
                buffer.append(d)
                while let end = buffer.firstIndex(of: 10) {
                    let one = Data(buffer[buffer.startIndex..<end])
                    buffer = Data(buffer[(end + 1)...])
                    await self?.receive(one)
                }
            }
            await self?.ended(p)
        }
        _ = try await send("initialize", ["clientInfo": ["name": "astro", "title": "Astro", "version": "0.9.0"],
                                          "capabilities": ["experimentalApi": true, "requestAttestation": false]])
        write(["method": "initialized"])
        // Codex should only answer here, so everything it lets us turn off is off. What is
        // left runs in a read-only sandbox, and every request to do more is refused.
        let off = ["shell_tool", "hooks", "plugins", "apps", "multi_agent", "goals", "view_image", "image_generation", "sleep_tool"]
        quiet = ["features": Dictionary(uniqueKeysWithValues: off.map { ($0, false) }), "agents": ["enabled": false],
                 "skills": ["include_instructions": false, "bundled": ["enabled": false]], "web_search": "disabled", "project_doc_max_bytes": 0,
                 // Codex tells the AI about its own sandbox. The AI then says it is read-only instead of
                 // giving Astro commands. The sandbox stays on; only the note about it is left out.
                 "include_permissions_instructions": false]
        let config = try? await send("config/read", [:])["config"] as? [String: Any]
        let servers = (config?["mcp_servers"] as? [String: Any] ?? [:]).keys
        if !servers.isEmpty { quiet["mcp_servers"] = Dictionary(uniqueKeysWithValues: servers.map { ($0, ["enabled": false]) }) }
    }

    func signedIn() async throws -> Bool {
        let a = try await call("account/read", [:])
        return a["account"] is [String: Any] || a["requiresOpenaiAuth"] as? Bool == false
    }

    /// Nil while the user is still signing in.
    func loginEnd(_ id: String) -> String?? { logins.removeValue(forKey: id) }

    func usualModel() async -> String {
        if let usual { return usual }
        let list = (try? await send("model/list", [:]))?["data"] as? [[String: Any]] ?? []
        let found = list.contains { $0["model"] as? String == Self.quick } ? Self.quick : ""
        if !list.isEmpty { usual = found }
        return found
    }

    func call(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        try await open()
        return try await send(method, params)
    }

    /// Codex always offers the AI a tool of its own, which can't reach the Mac. Without this
    /// the AI stops in the middle of an answer to look through it, which takes seconds.
    private static let noTools = "\n\nYour JSON lines are all you need: Astro carries them out on the Mac, and that works. Do not call or look for a tool, and never say that controls are missing. Write the steps you are sure of in one answer, each only once, then stop. When a step needs a control that you have not seen, stop: the next message shows the new screen, and you go on from there."

    func patience(_ model: String, _ effort: Effort) -> Double { (usualWait[model + effort.rawValue] ?? Patience()).seconds(effort) }

    /// These words came first, so the request goes on in this conversation.
    func keep(_ id: String, seconds: Double) {
        guard let kept = hopes[id] else { return }
        talk = kept
        hopes = [:]
        usualWait[kept.model + kept.asked.effort.rawValue, default: Patience()].add(seconds)
    }

    /// Asks in the running conversation, or in a new one. `again` is a second try beside the first, always in a new one.
    func ask(_ q: BrainRequest, model: String, picture: URL?, again: Bool = false) async throws -> (String, AsyncThrowingStream<String, Error>) {
        guard try await signedIn() else { throw BrainError("Sign in with ChatGPT in Astro’s window first.") }
        let model = model.isEmpty ? await usualModel() : model
        // A question that was dropped before its first words is still part of the conversation it was asked in.
        let old = again ? nil : talk ?? (hopes.count == 1 ? hopes.first?.value : nil)
        if !again { (talk, hopes) = (nil, [:]) }
        if let old, old.goesOn(with: q, model: model), await isFree(old.id) {
            // The first try may fail when Codex has closed the conversation. Then a new one takes over.
            // Noted before it is asked: the next question may come while Codex still takes this one in.
            hopes[old.id] = Talk(id: old.id, model: model, asked: q, questions: old.questions + 1)
            if let stream = try? await turn(old.id, old.next(q), q.effort, picture) {
                return (old.id, stream)
            }
        }
        try Task.checkCancellation()
        var thread: [String: Any] = ["cwd": FileManager.default.temporaryDirectory.path, "approvalPolicy": "never", "sandbox": "read-only",
                                     "ephemeral": true, "environments": [String](), "baseInstructions": q.system + Self.noTools, "config": quiet]
        if !model.isEmpty { thread["model"] = model }
        guard let id = (try await send("thread/start", thread)["thread"] as? [String: Any])?["id"] as? String else {
            throw BrainError("Codex did not start.")
        }
        let text = q.turns.map { ($0.role == .user ? "USER:\n" : "YOU:\n") + $0.text }.joined(separator: "\n\n")
        try Task.checkCancellation()
        hopes[id] = Talk(id: id, model: model, asked: q, questions: 1)
        return (id, try await turn(id, text, q.effort, picture))
    }

    /// An answer that was cut off has to end before the next question. If that takes long, a new conversation is quicker.
    private func isFree(_ thread: String) async -> Bool {
        for _ in 0..<30 where writing[thread] != nil { try? await Task.sleep(for: .milliseconds(10)) }
        return writing[thread] == nil && !Task.isCancelled
    }

    private func turn(_ id: String, _ text: String, _ effort: Effort, _ picture: URL?) async throws -> AsyncThrowingStream<String, Error> {
        let (stream, out) = AsyncThrowingStream<String, Error>.makeStream()
        answers[id] = out
        merging[id] = AnswerPieces()
        writing[id] = ""
        var parts: [[String: Any]] = [["type": "text", "text": text, "text_elements": [String]()]]
        if let picture { parts.append(["type": "localImage", "path": picture.path]) }
        do {
            let turn = (try await send("turn/start", ["threadId": id, "input": parts, "effort": effort.rawValue])["turn"] as? [String: Any])?["id"] as? String
            if let turn, writing[id] != nil { writing[id] = turn }
            out.onTermination = { [weak self] end in
                guard case .cancelled = end, let turn else { return }
                Task { await self?.interrupt(id, turn) }
            }
        } catch {
            (answers[id], merging[id], writing[id], hopes[id]) = (nil, nil, nil, nil)
            throw error
        }
        return stream
    }

    private func interrupt(_ thread: String, _ turn: String) {
        // The conversation may be at its next question already.
        guard writing[thread] == turn, answers.removeValue(forKey: thread) != nil else { return }
        lastID += 1
        write(["id": lastID, "method": "turn/interrupt", "params": ["threadId": thread, "turnId": turn]])
    }

    private func send(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        guard process?.isRunning == true else { throw BrainError("Codex stopped.") }
        lastID += 1
        let id = lastID
        return try await withCheckedThrowingContinuation { c in
            waiting[id] = c
            write(["id": id, "method": method, "params": params])
            Task { [weak self] in
                guard let seconds = self?.longestWait else { return }
                try? await Task.sleep(for: .seconds(seconds))
                await self?.giveUp(id)
            }
        }
    }

    /// Codex itself answers these calls within a second or two, the AI's words come separately.
    private let longestWait: Double

    /// A Codex that hangs is closed, so that the next request starts a new one.
    private func giveUp(_ id: Int) {
        guard let c = waiting.removeValue(forKey: id) else { return }
        c.resume(throwing: BrainError("Codex did not answer. Ask me again, and it starts anew."))
        // It may be a call of a try that was dropped, while Codex writes the answer that counts.
        if Date().timeIntervalSince(lastHeard) > 5 { close() }
    }

    private func write(_ message: [String: Any]) {
        guard let input, process?.isRunning == true, var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(10)
        try? input.write(contentsOf: data)
    }

    private var lastHeard = Date.distantPast

    private func receive(_ data: Data) {
        lastHeard = Date()
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        guard let method = o["method"] as? String else {
            guard let id = o["id"] as? Int, let c = waiting.removeValue(forKey: id) else { return }
            if let e = o["error"] as? [String: Any] {
                c.resume(throwing: BrainError("Codex: " + String((e["message"] as? String ?? "unknown error").prefix(200))))
            } else { c.resume(returning: o["result"] as? [String: Any] ?? [:]) }
            return
        }
        if let id = o["id"] {
            refuse(id, method)
            return
        }
        let p = o["params"] as? [String: Any] ?? [:]
        if method == "account/login/completed", let id = p["loginId"] as? String {
            logins[id] = .some(p["success"] as? Bool == true ? nil : p["error"] as? String ?? "it was cancelled")
            return
        }
        guard let thread = p["threadId"] as? String else { return }
        if method == "turn/completed" { writing[thread] = nil }
        guard let out = answers[thread] else { return }
        switch method {
        case "item/agentMessage/delta": 
            if let d = p["delta"] as? String, let new = merging[thread]?.add(d, of: p["itemId"] as? String ?? ""), !new.isEmpty { out.yield(new) }
            if merging[thread]?.isStuck == true, let turn = writing[thread] {
                interrupt(thread, turn)
                out.finish()
            }
        case "error": if p["willRetry"] as? Bool != true { fail(thread, p["error"]) }
        case "turn/completed":
            let turn = p["turn"] as? [String: Any]
            if turn?["status"] as? String == "failed" { fail(thread, turn?["error"]) } else {
                if let rest = merging[thread]?.rest(), !rest.isEmpty { out.yield(rest) }
                answers[thread] = nil
                out.finish()
            }
        default: break
        }
    }

    private func fail(_ thread: String, _ error: Any?) {
        if talk?.id == thread { talk = nil }
        hopes[thread] = nil
        let said = (error as? [String: Any])?["message"] as? String ?? "The answer failed."
        answers.removeValue(forKey: thread)?.finish(throwing: BrainError("ChatGPT: " + String(said.prefix(200))))
    }

    /// Codex may ask to run something. The answer is always no: only Astro acts, by its own rules.
    private func refuse(_ id: Any, _ method: String) {
        let no: [String: Any]?
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval": no = ["decision": "decline"]
        case "mcpServer/elicitation/request": no = ["action": "decline", "content": NSNull(), "_meta": NSNull()]
        case "item/tool/call": no = ["contentItems": [String](), "success": false]
        default: no = nil
        }
        if let no { write(["id": id, "result": no]) } else { write(["id": id, "error": ["code": -32601, "message": "Not available in Astro"]]) }
    }

    private func ended(_ p: Process) {
        if p === process { close() }
    }

    func close() {
        try? input?.close()
        if process?.isRunning == true { process?.terminate() }
        process = nil
        input = nil
        opening = nil
        (talk, hopes, writing, merging) = (nil, [:], [:], [:])
        let calls = waiting.values, open = answers.values
        waiting = [:]
        answers = [:]
        calls.forEach { $0.resume(throwing: BrainError("Codex stopped.")) }
        open.forEach { $0.finish(throwing: BrainError("Codex stopped.")) }
    }
}

/// One conversation with Codex, for all questions of one request.
struct Talk {
    let id: String
    let model: String
    let asked: BrainRequest
    let questions: Int
    /// Old screens stay in a conversation, so it gets slower with time.
    static let longest = 8

    /// Whether `q` only adds the last answer and a new question to what was asked before.
    func goesOn(with q: BrainRequest, model: String) -> Bool {
        let old = asked.turns.dropLast()
        return questions < Self.longest && model == self.model && q.system == asked.system
            && q.turns.count == asked.turns.count + 2 && q.turns.starts(with: old)
    }

    /// Only what is new. Astro may have stopped reading the last answer early, so it says how much counted.
    func next(_ q: BrainRequest) -> String {
        "Of your last answer, Astro read only this:\n" + q.turns[q.turns.count - 2].text
            + "\n\nEvery screen and picture before this message is out of date.\n\n" + (q.turns.last?.text ?? "")
    }
}

/// Puts the parts of one answer together. After a break the AI often starts over, and a step must not run twice.
struct AnswerPieces {
    private var part: String?
    private var given = "", waiting = ""
    /// Lines of the earlier parts that may come again, in their order.
    private var again: ArraySlice<String> = []
    private var isFirst = true
    /// Blank characters in a row at the end.
    private var blanks = 0
    /// The AI wrote its steps and now sends nothing but blank lines, which can go on for a minute.
    var isStuck: Bool { blanks > 60 && given.contains("}") }

    /// The words that are new.
    mutating func add(_ words: String, of part: String) -> String {
        var new = ""
        let end = words.reversed().prefix { $0.isWhitespace }.count
        blanks = end == words.count ? blanks + end : end
        if self.part != part {
            if self.part != nil {
                new = rest() + "\n"
                isFirst = false
                again = given.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }[...]
            }
            self.part = part
        }
        if isFirst {
            given += words
            return new + words
        }
        waiting += words
        while let end = waiting.firstIndex(of: "\n") {
            new += fresh(String(waiting[...end]))
            waiting = String(waiting[waiting.index(after: end)...])
        }
        // A whole step does not wait for the end of its line.
        if waiting.hasSuffix("}"), (try? JSONSerialization.jsonObject(with: Data(waiting.utf8))) != nil { new += rest() }
        return new
    }

    /// What is left when the answer ends.
    mutating func rest() -> String {
        let new = waiting.isEmpty ? "" : fresh(waiting)
        waiting = ""
        return new
    }

    private mutating func fresh(_ line: String) -> String {
        let bare = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if bare.isEmpty { return "" }
        if bare == again.first { again.removeFirst(); return "" }
        // From here on it says something new, so a line like an earlier one is meant.
        again = []
        given += line.hasSuffix("\n") ? line : line + "\n"
        return line
    }
}
#endif
