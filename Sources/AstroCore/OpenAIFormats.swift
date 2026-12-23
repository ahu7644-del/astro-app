import Foundation

/// OpenAI's chat format, which most other services and local apps speak too.
/// It has no computer use of its own, so every AI here drives with JSON lines.
public struct OpenAIChatFormat: AIFormat {
    public init() {}

    public func path(model: String, streams: Bool) -> String { "/chat/completions" }
    public func headers(key: String) -> [String: String] { bearer(key) }

    public func body(for q: BrainRequest, model: String, drive: DriveMode, thinking: ThinkingSetting, streams: Bool) -> [String: Any] {
        var messages: [[String: Any]] = [["role": "system", "content": q.system]]
        let last = q.turns.count - 1
        for (i, t) in q.turns.enumerated() {
            if i == last, let image = q.image {
                let parts: [[String: Any]] = [
                    ["type": "text", "text": t.text],
                    ["type": "image_url", "image_url": ["url": dataURL(image)]],
                ]
                messages.append(["role": t.role.rawValue, "content": parts])
            } else {
                messages.append(["role": t.role.rawValue, "content": t.text])
            }
        }
        var body: [String: Any] = ["model": model, "stream": streams, "messages": messages]
        if thinking == .effort { body["reasoning_effort"] = q.effort.rawValue }
        return body
    }

    public func reader(drive: DriveMode, picture: PictureSize?) -> any AnswerReader { ChatReader() }
}

/// OpenAI's Responses format. Only here do its models offer their own computer use.
public struct OpenAIResponsesFormat: AIFormat {
    public init() {}

    /// Models whose page in OpenAI's docs lists computer use as supported.
    private static let native: Set<String> = [
        "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6-astra", "gpt-6.2-sol", "gpt-6.1-sol", "gpt-6-sol", "gpt-6.1-terra", "gpt-6-luna",
        "gpt-5.6", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5", "gpt-5.4", "gpt-5.4-pro", "gpt-5.4-mini",
    ]

    /// False for every model the docs don't name, so a new one starts with JSON lines.
    public static func hasNative(model: String) -> Bool {
        // A dated version, such as "gpt-5.4-2026-03-05", can do what its model can.
        let name = model.lowercased().replacingOccurrences(of: #"-\d{4}-\d{2}-\d{2}$"#, with: "", options: .regularExpression)
        return native.contains(name)
    }

    public func path(model: String, streams: Bool) -> String { "/responses" }
    public func headers(key: String) -> [String: String] { bearer(key) }

    public func body(for q: BrainRequest, model: String, drive: DriveMode, thinking: ThinkingSetting, streams: Bool) -> [String: Any] {
        let last = q.turns.count - 1
        var input: [[String: Any]] = []
        for (i, t) in q.turns.enumerated() {
            var parts: [[String: Any]] = [["type": t.role == .user ? "input_text" : "output_text", "text": t.text]]
            if i == last, t.role == .user, let image = q.image {
                // "original" keeps the picture's own pixels, so positions need no conversion. Other models may not know it.
                let detail = drive == .native || Self.hasNative(model: model) ? "original" : "high"
                parts.append(["type": "input_image", "image_url": dataURL(image), "detail": detail])
            }
            input.append(["type": "message", "role": t.role.rawValue, "content": parts])
        }
        let instructions = drive == .native ? q.system + "\n\n" + NativeStep.instructions : q.system
        // Nothing is kept at the service: every question brings all it needs.
        var body: [String: Any] = ["model": model, "stream": streams, "store": false, "input": input, "instructions": instructions]
        if thinking == .effort { body["reasoning"] = ["effort": q.effort.rawValue] }
        if drive == .native { body["tools"] = [["type": "computer"]] }
        return body
    }

    public func reader(drive: DriveMode, picture: PictureSize?) -> any AnswerReader { ResponsesReader(drive: drive, picture: picture) }
}

// MARK: - Reading

private struct ChatReader: AnswerReader {
    private var spoke = false
    private var refusal = ""
    /// Thrown at the end, so that words in the same event are not lost.
    private var problem: BrainError?

    init() {}

    mutating func read(event o: [String: Any]) throws -> String? { try read(o) }
    mutating func read(whole o: [String: Any]) throws -> String? { try read(o) }

    mutating func end() throws -> String? {
        if !refusal.isEmpty { throw declined(refusal) }
        if let problem { throw problem }
        return nil
    }

    private mutating func read(_ o: [String: Any]) throws -> String? {
        if let e = serviceError(o["error"]) { throw e }
        guard let choice = (o["choices"] as? [[String: Any]])?.first else { return nil }
        if let e = serviceError(choice["error"]) { throw e }
        // A stream may close with the whole message, which was said by then.
        let message = choice["delta"] as? [String: Any] ?? (spoke ? nil : choice["message"] as? [String: Any])
        // Thinking comes in fields of its own, which are not read.
        let words = text(of: message?["content"])
        if let r = message?["refusal"] as? String { refusal += r }
        if !words.isEmpty { spoke = true }
        switch choice["finish_reason"] as? String {
        case "content_filter": problem = BrainError("The AI service blocked this answer.")
        case "length" where !spoke: problem = BrainError("The AI ran out of room before it answered.")
        default: break
        }
        return words.isEmpty ? nil : words
    }

    /// Plain text, or a list of parts.
    private func text(of content: Any?) -> String {
        if let s = content as? String { return s }
        let parts = content as? [[String: Any]] ?? []
        return parts.filter { ($0["type"] as? String ?? "text") == "text" }.compactMap { $0["text"] as? String }.joined()
    }
}

private struct ResponsesReader: AnswerReader {
    let drive: DriveMode
    let picture: PictureSize?

    private var said = ""
    private var called = false
    /// The words so far do not end with a line break.
    private var midLine = false
    /// Words of the message that is arriving came piece by piece.
    private var streamed = false
    /// Finished parts came one by one, so the closing event brings nothing new.
    private var gotItems = false
    private var refusal = ""
    private var problem: BrainError?

    init(drive: DriveMode, picture: PictureSize?) { (self.drive, self.picture) = (drive, picture) }

    mutating func read(event o: [String: Any]) throws -> String? {
        switch o["type"] as? String ?? "" {
        case "response.output_text.delta":
            guard let t = o["delta"] as? String, !t.isEmpty else { return nil }
            streamed = true
            return say(t)
        case "response.refusal.delta":
            refusal += o["delta"] as? String ?? ""
            return nil
        case "response.output_item.done":
            guard let item = o["item"] as? [String: Any] else { return nil }
            gotItems = true
            return read(item: item)
        case "response.completed", "response.incomplete", "response.failed":
            return try close(o["response"] as? [String: Any] ?? [:], type: o["type"] as? String)
        case "error":
            throw serviceError(o["error"]) ?? serviceError(o) ?? BrainError("The AI service reported an error.")
        default:
            if let e = serviceError(o["error"]) { throw e }
            return nil
        }
    }

    mutating func read(whole o: [String: Any]) throws -> String? { try close(o, type: nil) }

    mutating func end() throws -> String? {
        if !refusal.isEmpty { throw declined(refusal) }
        if let problem { throw problem }
        let prose = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard drive == .native, !called, !prose.isEmpty, !prose.contains("{") else { return nil }
        return translated(NativeStep.line(["do": "done", "text": String(prose.prefix(600))]))
    }

    /// The whole answer, on its own or at the end of a stream.
    private mutating func close(_ r: [String: Any], type: String?) throws -> String? {
        if let e = serviceError(r["error"]) { throw e }
        let status = r["status"] as? String
        if type == "response.failed" || status == "failed" { throw BrainError("The AI service could not finish the answer.") }
        var out = ""
        if !gotItems {
            for item in r["output"] as? [[String: Any]] ?? [] { out += read(item: item) ?? "" }
        }
        if type == "response.incomplete" || status == "incomplete" {
            let reason = (r["incomplete_details"] as? [String: Any])?["reason"] as? String
            switch reason {
            case "content_filter": problem = BrainError("The AI service blocked this answer.")
            case "max_output_tokens": problem = BrainError("The AI ran out of room before its answer was complete.")
            default: problem = BrainError("The AI service stopped before the answer was complete.")
            }
        }
        return out.isEmpty ? nil : out
    }

    private mutating func read(item: [String: Any]) -> String? {
        switch item["type"] as? String ?? "" {
        case "message":
            let known = streamed
            streamed = false
            let parts = item["content"] as? [[String: Any]] ?? []
            if refusal.isEmpty { refusal = parts.compactMap { $0["refusal"] as? String }.joined() }
            guard !known else { return nil }
            let words = parts.filter { $0["type"] as? String == "output_text" }.compactMap { $0["text"] as? String }.joined()
            return words.isEmpty ? nil : say(words)
        case "computer_call" where drive == .native:
            called = true
            return translated(steps(item))
        default: return nil
        }
    }

    private mutating func say(_ t: String) -> String {
        said += t
        midLine = !t.hasSuffix("\n")
        return t
    }

    private mutating func translated(_ lines: String) -> String {
        defer { midLine = false }
        return (midLine ? "\n" : "") + lines
    }

    /// All steps of one call. A refused one ends the round, so nothing after it runs.
    private func steps(_ call: [String: Any]) -> String {
        let checks = call["pending_safety_checks"] as? [Any] ?? []
        if !checks.isEmpty {
            let why = checks.compactMap { c -> String? in
                let check = c as? [String: Any]
                return check?["message"] as? String ?? check?["code"] as? String
            }.joined(separator: " ")
            // The advice comes first, because long lines are cut when they are reported back.
            return NativeStep.refuse("do this unasked", "Write the step as a JSON line with \"careful\":true, so the user is asked. Safety check: " + String(why.prefix(300)))
        }
        if call["status"] as? String == "incomplete" { return NativeStep.refuse("do half a call", "The call was cut off. Write it again.") }
        // Older models send one action instead of a list.
        let actions = call["actions"] as? [[String: Any]] ?? (call["action"] as? [String: Any]).map { [$0] } ?? []
        return actions.isEmpty ? NativeStep.look() : actions.map { step($0) }.joined()
    }

    private func step(_ a: [String: Any]) -> String {
        func number(_ k: String) -> Double? { (a[k] as? NSNumber)?.doubleValue }
        let type = a["type"] as? String ?? "", keys = a["keys"] as? [String] ?? []
        switch type {
        case "click":
            let button = a["button"] as? String ?? "left"
            guard button == "left" else {
                return NativeStep.refuse(button + " click", "Only the left button works. Use a menu, a shortcut or a listed control.")
            }
            guard keys.isEmpty else { return NativeStep.refuse("click with a key held", "Click without keys, or use a shortcut.") }
            guard let x = number("x"), let y = number("y") else { return NativeStep.refuse("click", "The position is missing.") }
            return NativeStep.click(x: x, y: y)
        case "double_click": return NativeStep.refuse("double click", "Click once and press return, or use \"press\" on a listed control.")
        case "drag": return NativeStep.refuse("drag", "Use a shortcut, a menu or a listed control.")
        case "keypress": return NativeStep.keys(keys)
        case "type": return NativeStep.type(a["text"] as? String ?? "")
        case "scroll":
            guard keys.isEmpty else { return NativeStep.refuse("scroll with a key held", "Scroll without keys, or use a shortcut.") }
            let right = number("scroll_x") ?? 0, down = number("scroll_y") ?? 0, page = max(picture?.height ?? 800, 1)
            var lines = ""
            if down != 0 { lines += NativeStep.scroll(down > 0 ? .down : .up, pages: abs(down) / page) }
            if right != 0 { lines += NativeStep.scroll(right > 0 ? .right : .left, pages: abs(right) / page) }
            return lines.isEmpty ? NativeStep.look() : lines
        case "wait": return NativeStep.wait(1)
        case "move", "screenshot": return NativeStep.look()
        default: return NativeStep.refuse(String(type.prefix(40)), "Astro does not know this action. Use a JSON line.")
        }
    }
}

// MARK: - Shared by both

/// Local apps need no key, and some refuse an empty one.
private func bearer(_ key: String) -> [String: String] { key.isEmpty ? [:] : ["Authorization": "Bearer " + key] }

private func dataURL(_ image: Data) -> String { "data:image/jpeg;base64," + image.base64EncodedString() }

private func declined(_ why: String) -> BrainError { BrainError("The AI declined this request: " + String(why.prefix(200))) }

/// The service's own message, nil when there is no error in it.
private func serviceError(_ found: Any?) -> BrainError? {
    if let s = found as? String { return s.isEmpty ? nil : BrainError(withoutKey(s)) }
    guard let e = found as? [String: Any], !e.isEmpty else { return nil }
    let names = [e["code"] as? String, e["type"] as? String].compactMap { $0 }
    let number = (e["code"] as? NSNumber)?.intValue ?? 0
    let passing = number == 408 || number == 429 || number >= 500
        || names.contains { ["server_error", "rate_limit_exceeded", "server_is_overloaded"].contains($0) }
    return BrainError(withoutKey(e["message"] as? String ?? "The AI service reported an error."), passing: passing)
}

/// Some services repeat part of a wrong key in their message.
private func withoutKey(_ message: String) -> String {
    String(message.replacingOccurrences(of: #"\bsk-[^\s,"]+"#, with: "(key)", options: .regularExpression).prefix(300))
}
