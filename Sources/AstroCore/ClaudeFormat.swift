import Foundation

/// Claude's Messages format, with Astro's JSON lines or with Claude's own computer use.
public struct ClaudeFormat: AIFormat {
    public init() {}

    static let toolset = "computer_toolset_20260801"
    /// What Astro can't do. Claude never hears of these, which is quicker than turning them down.
    static let withheld = ["zoom", "right_click", "middle_click", "double_click", "triple_click", "left_click_drag", "left_mouse_down", "left_mouse_up", "hold_key"]
    /// The models that take this toolset without a beta header, from Claude's docs.
    private static let nativeModels: Set<String> = [
        "claude-fable-5", "claude-fable-5-1", "claude-fable-5-2", "claude-mythos-5", "claude-mythos-5-1", "claude-mythos-5-2",
        "claude-opus-4-8", "claude-opus-5", "claude-opus-5-5", "claude-opus-5-6",
        "claude-sonnet-5", "claude-sonnet-5-5", "claude-sonnet-5-6", "claude-haiku-5-5",
    ]

    /// Whether this model takes the computer use Astro speaks. False for every model Astro does not know.
    public static func hasNative(model: String) -> Bool {
        var name = model.lowercased()
        // Some names end with the day the model came out.
        if let day = name.range(of: "-20[0-9]{6}$", options: .regularExpression) { name.removeSubrange(day) }
        return nativeModels.contains(name)
    }

    public func path(model: String, streams: Bool) -> String { "/messages" }

    public func headers(key: String) -> [String: String] {
        var h = ["anthropic-version": "2026-10-21"]
        if !key.isEmpty { h["x-api-key"] = key }
        return h
    }

    public func body(for q: BrainRequest, model: String, drive: DriveMode, thinking: ThinkingSetting, streams: Bool) -> [String: Any] {
        let last = q.turns.count - 1
        var messages: [[String: Any]] = []
        for (i, t) in q.turns.enumerated() {
            guard i == last, let image = q.image else {
                messages.append(["role": t.role.rawValue, "content": t.text])
                continue
            }
            let source: [String: Any] = ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]
            let content: [[String: Any]] = [["type": "image", "source": source], ["type": "text", "text": t.text]]
            messages.append(["role": t.role.rawValue, "content": content])
        }
        let words = drive == .native ? q.system + "\n\n" + NativeStep.instructions : q.system
        // Tools come before the system text in Claude's cache, so this one mark covers both.
        let system: [[String: Any]] = [["type": "text", "text": words, "cache_control": ["type": "ephemeral"]]]
        var body: [String: Any] = ["model": model, "max_tokens": 16000, "stream": streams, "messages": messages, "system": system]
        if thinking == .effort { body["output_config"] = ["effort": q.effort.rawValue] }
        if drive == .native {
            var configs: [String: Any] = [:]
            for name in Self.withheld { configs[name] = ["enabled": false] }
            let tool: [String: Any] = ["type": Self.toolset, "configs": configs]
            body["tools"] = [tool]
        }
        return body
    }

    /// Claude counts in pixels of the picture it was sent, so the size is not needed.
    public func reader(drive: DriveMode, picture: PictureSize?) -> any AnswerReader { ClaudeReader(native: drive == .native) }
}

/// Reads Claude's answer, streamed or whole.
struct ClaudeReader: AnswerReader {
    let native: Bool
    /// The call that is still arriving. Its input comes as pieces of JSON.
    private var call: (name: String, toolset: String?, start: [String: Any], json: String)?
    /// A call that ended without a readable input. Only the reason why Claude stopped tells if it was cut off.
    private var broken: String?
    private var hadCall = false, hadBrace = false, cutOff = false
    private var prose = "", atLineStart = true

    init(native: Bool) { self.native = native }

    mutating func read(event o: [String: Any]) throws -> String? {
        try Self.check(o)
        switch o["type"] as? String {
        case "content_block_start":
            let block = o["content_block"] as? [String: Any] ?? [:]
            var out = ""
            if let left = call { call = nil; broken = left.name }
            // More came after it, so it was not cut off.
            out += complain()
            switch block["type"] as? String {
            case "text": out += say(block["text"] as? String ?? "")
            case "tool_use":
                call = (name: block["name"] as? String ?? "", toolset: block["toolset_name"] as? String, start: block["input"] as? [String: Any] ?? [:], json: "")
                hadCall = true
            default: break
            }
            return out.isEmpty ? nil : out
        case "content_block_delta":
            let delta = o["delta"] as? [String: Any] ?? [:]
            switch delta["type"] as? String {
            case "text_delta":
                let out = say(delta["text"] as? String ?? "")
                return out.isEmpty ? nil : out
            case "input_json_delta": call?.json += delta["partial_json"] as? String ?? ""
            // Thinking and its signature are for Claude alone.
            default: break
            }
            return nil
        case "content_block_stop":
            guard let c = call else { return nil }
            call = nil
            let input: [String: Any]? = c.json.isEmpty ? c.start : (try? JSONSerialization.jsonObject(with: Data(c.json.utf8))) as? [String: Any]
            let out = step(c.name, c.toolset, input)
            return out.isEmpty ? nil : out
        case "message_delta":
            guard let why = (o["delta"] as? [String: Any])?["stop_reason"] as? String else { return nil }
            let out = stopped(why)
            return out.isEmpty ? nil : out
        default: return nil
        }
    }

    mutating func read(whole o: [String: Any]) throws -> String? {
        try Self.check(o)
        let why = o["stop_reason"] as? String ?? ""
        let blocks = o["content"] as? [[String: Any]] ?? []
        var out = ""
        for (i, block) in blocks.enumerated() {
            out += complain()
            switch block["type"] as? String {
            case "text": out += say(block["text"] as? String ?? "")
            case "tool_use":
                hadCall = true
                // The last call of a cut off answer may be half of one.
                if i == blocks.count - 1, Self.isCut(why) { break }
                out += step(block["name"] as? String ?? "", block["toolset_name"] as? String, block["input"] as? [String: Any])
            default: break
            }
        }
        out += stopped(why)
        return out.isEmpty ? nil : out
    }

    mutating func end() throws -> String? {
        call = nil
        broken = nil
        let text = prose.trimmingCharacters(in: .whitespacesAndNewlines)
        prose = ""
        // Half a sentence is no sign that the work is done.
        guard native, !hadCall, !hadBrace, !cutOff, !text.isEmpty else { return nil }
        return emit(NativeStep.line(["do": "done", "text": String(text.prefix(600))]))
    }

    // MARK: - Parts

    private static func isCut(_ why: String) -> Bool { why == "max_tokens" || why == "model_context_window_exceeded" }

    private static func check(_ o: [String: Any]) throws {
        if let e = o["error"] as? [String: Any] {
            let passing = ["overloaded_error", "rate_limit_error", "api_error", "timeout_error"].contains(e["type"] as? String ?? "")
            throw BrainError(e["message"] as? String ?? "The AI service reported an error.", passing: passing)
        }
        let delta = o["delta"] as? [String: Any]
        if o["stop_reason"] as? String == "refusal" || delta?["stop_reason"] as? String == "refusal" { throw BrainError("Claude declined this request.") }
    }

    private mutating func stopped(_ why: String) -> String {
        if Self.isCut(why) {
            cutOff = true
            broken = nil
        }
        return complain()
    }

    /// Tells Claude about a call that could not be read.
    private mutating func complain() -> String {
        guard let name = broken else { return "" }
        broken = nil
        return emit(NativeStep.refuse(String(name.prefix(40)), "The call was incomplete. Send it again."))
    }

    private mutating func say(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        if text.contains("{") { hadBrace = true }
        if native { prose += text }
        atLineStart = text.hasSuffix("\n")
        return text
    }

    /// Puts a step on a line of its own.
    private mutating func emit(_ line: String) -> String {
        guard !line.isEmpty else { return "" }
        let out = atLineStart ? line : "\n" + line
        atLineStart = true
        return out
    }

    private mutating func step(_ name: String, _ toolset: String?, _ input: [String: Any]?) -> String {
        // Without the computer tool there is nothing Claude could call.
        guard native else { return "" }
        let needsInput = ["left_click", "type", "key", "scroll", "wait"].contains(name)
        guard let input, !(input.isEmpty && needsInput) else { broken = name; return "" }
        // Another tool may have a call of the same name.
        if let toolset, toolset != "computer" { return emit(NativeStep.refuse(String(name.prefix(40)), "There is no such tool here.")) }
        return emit(Self.translate(name, input))
    }

    /// One call as Astro's JSON lines.
    static func translate(_ name: String, _ input: [String: Any]) -> String {
        func refuse(_ why: String) -> String { NativeStep.refuse(String(name.prefix(40)), why) }
        let text = input["text"] as? String ?? ""
        switch name {
        case "left_click":
            guard text.isEmpty else { return refuse("Astro can't hold keys during a click. Use the keyboard or a listed control.") }
            guard let at = input["coordinate"] as? [NSNumber], at.count == 2 else { return refuse("A click needs a coordinate [x, y] in the newest screenshot.") }
            return NativeStep.click(x: at[0].doubleValue, y: at[1].doubleValue)
        case "type":
            guard input["text"] is String else { return refuse("It needs the text to type.") }
            return NativeStep.type(text)
        case "key":
            guard !text.isEmpty else { return refuse("It needs the keys to press.") }
            // Clamped before it becomes a whole number, so a wild one can't crash.
            let times = Int(min(max((input["repeat"] as? NSNumber)?.doubleValue ?? 1, 1), 10))
            return String(repeating: NativeStep.keys([text]), count: times)
        case "scroll":
            guard text.isEmpty else { return refuse("Astro can't hold keys while it scrolls. Scroll left or right by direction, or use the keyboard.") }
            guard let d = Action.Direction(rawValue: input["scroll_direction"] as? String ?? "") else { return refuse("scroll_direction is up, down, left or right.") }
            // Claude counts clicks of a mouse wheel. About ten of them make a page.
            return NativeStep.scroll(d, pages: ((input["scroll_amount"] as? NSNumber)?.doubleValue ?? 10) / 10)
        case "wait": return NativeStep.wait((input["duration"] as? NSNumber)?.doubleValue ?? 1)
        case "screenshot", "mouse_move", "cursor_position": return NativeStep.look()
        case "zoom": return refuse("Astro can't zoom in. Read the list of controls, or make the page larger with cmd and =.")
        case "right_click", "middle_click": return refuse("Astro has only the left button. Use the menu bar, a shortcut or a listed control.")
        case "double_click", "triple_click": return refuse("Astro can't click more than once. Click the item, then use the keyboard, such as cmd+o to open it.")
        case "left_click_drag", "left_mouse_down", "left_mouse_up": return refuse("Astro can't drag. Use the keyboard, a menu or a listed control.")
        case "hold_key": return refuse("Astro can't hold a key. Press it with key and repeat.")
        default: return refuse("Astro does not know this call. Use a JSON line or another call.")
        }
    }
}
