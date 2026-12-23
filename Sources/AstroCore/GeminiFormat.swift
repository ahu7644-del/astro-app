import Foundation

/// Speaks to Gemini through `generateContent`.
public struct GeminiFormat: AIFormat {
    public init() {}

    /// The models Google's docs list with computer use. The names must match in full, because their voice and picture versions have none.
    private static let native: Set<String> = [
        "gemini-4-argon", "gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.5-flash", "gemini-3.5-flash-lite", "gemini-3-flash-preview",
    ]
    /// False also when nobody knows.
    public static func hasNative(model: String) -> Bool { native.contains(name(model)) }

    /// The service's own list writes "models/" before each name.
    private static func name(_ model: String) -> String {
        let m = model.lowercased()
        return m.hasPrefix("models/") ? String(m.dropFirst(7)) : m
    }

    public func path(model: String, streams: Bool) -> String {
        let bare = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
        let safe = bare.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._"))) ?? bare
        return "/models/\(safe):" + (streams ? "streamGenerateContent?alt=sse" : "generateContent")
    }

    public func headers(key: String) -> [String: String] { ["x-goog-api-key": key] }

    public func body(for q: BrainRequest, model: String, drive: DriveMode, thinking: ThinkingSetting, streams: Bool) -> [String: Any] {
        let last = q.turns.count - 1
        var contents: [[String: Any]] = []
        for (i, t) in q.turns.enumerated() {
            var parts: [[String: Any]] = [["text": t.text]]
            if i == last, let image = q.image {
                let data: [String: Any] = ["mime_type": "image/jpeg", "data": image.base64EncodedString()]
                parts.append(["inline_data": data])
            }
            contents.append(["role": t.role == .user ? "user" : "model", "parts": parts])
        }
        let system = drive == .native ? q.system + "\n\n" + NativeStep.instructions : q.system
        let systemParts: [[String: Any]] = [["text": system]]
        var body: [String: Any] = ["contents": contents, "system_instruction": ["parts": systemParts] as [String: Any]]
        if drive == .native {
            let tool: [String: Any] = ["computer_use": Self.computer(model)]
            body["tools"] = [tool]
        }
        if thinking == .effort, let config = Self.thinking(q.effort, model: model) {
            body["generationConfig"] = ["thinkingConfig": config] as [String: Any]
        }
        return body
    }

    /// The computer tool, without the calls Astro can't carry out and without those that only cost a round.
    private static func computer(_ model: String) -> [String: Any] {
        // The desktop came with Gemini 3.5 Flash. The one before it knows only a browser, and other names for the calls.
        if name(model).hasPrefix("gemini-3-") {
            return ["environment": "ENVIRONMENT_BROWSER", "excluded_predefined_functions": ["open_web_browser", "hover_at", "drag_and_drop"]]
        }
        return ["environment": "ENVIRONMENT_DESKTOP", "excluded_predefined_functions": [
            "double_click", "triple_click", "middle_click", "right_click", "mouse_down", "mouse_up", "move", "drag_and_drop",
            "key_down", "key_up", "take_screenshot",
        ]]
    }

    /// Gemini 3 and later take a level, 2.5 takes a number of tokens. Nil for any other model, so that no question is refused over it.
    private static func thinking(_ effort: Effort, model: String) -> [String: Any]? {
        let m = name(model)
        if m.hasPrefix("gemini-2.5") {
            let shortest = m.hasPrefix("gemini-2.5-pro") ? 128 : 0
            switch effort {
            case .fast: return ["thinkingBudget": shortest]
            case .balanced: return ["thinkingBudget": 1024]
            case .smart: return ["thinkingBudget": 8192]
            }
        }
        guard m.hasPrefix("gemini-3") || m.hasPrefix("gemini-4") else { return nil }
        // The others answer "minimal" with an error.
        let knowsMinimal = ["gemini-3.6-flash", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3-flash"].contains { m.hasPrefix($0) }
        return ["thinkingLevel": effort == .fast && knowsMinimal ? "minimal" : effort.rawValue]
    }

    public func reader(drive: DriveMode, picture: PictureSize?) -> any AnswerReader { GeminiReader(drive: drive, picture: picture) }
}

/// Reads Gemini's answers. A streamed event looks like a whole answer, and a call always comes in one piece.
struct GeminiReader: AnswerReader {
    let drive: DriveMode
    let picture: PictureSize?
    private var prose = ""
    private var called = false
    /// The answer stopped before its end, so its words finish nothing.
    private var cut = false
    private var atLineStart = true

    init(drive: DriveMode, picture: PictureSize?) { (self.drive, self.picture) = (drive, picture) }

    mutating func read(event o: [String: Any]) throws -> String? { try read(o) }
    mutating func read(whole o: [String: Any]) throws -> String? { try read(o) }

    mutating func end() throws -> String? {
        guard drive == .native, !called, !cut, !prose.contains("{") else { return nil }
        let words = prose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        return (atLineStart ? "" : "\n") + NativeStep.line(["do": "done", "text": String(words.prefix(600))])
    }

    private mutating func read(_ o: [String: Any]) throws -> String? {
        if let e = o["error"] as? [String: Any] {
            let code = (e["code"] as? NSNumber)?.intValue ?? 0
            throw BrainError(e["message"] as? String ?? "The AI service reported an error.", passing: code == 429 || code == 408 || code >= 500)
        }
        if let f = Self.object(o, "promptFeedback", "prompt_feedback"), let why = (f["blockReason"] ?? f["block_reason"]) as? String {
            throw BrainError("Gemini refused this request (\(why)). It may be about what is on the screen.")
        }
        guard let answer = (o["candidates"] as? [[String: Any]])?.first else { return nil }
        try check(answer)
        var out = ""
        for part in (answer["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? [] where part["thought"] as? Bool != true {
            if let text = part["text"] as? String, !text.isEmpty {
                out += text
                if drive == .native { prose += text }
                atLineStart = text.hasSuffix("\n")
            }
            if drive == .native, let call = Self.object(part, "functionCall", "function_call") {
                out += (atLineStart ? "" : "\n") + step(call)
                atLineStart = true
                called = true
            }
        }
        return out.isEmpty ? nil : out
    }

    /// Why the answer ended. What came with a refusal is not used.
    private mutating func check(_ answer: [String: Any]) throws {
        guard let why = (answer["finishReason"] ?? answer["finish_reason"]) as? String else { return }
        let said = ((answer["finishMessage"] ?? answer["finish_message"]) as? String).map { ": " + String($0.prefix(200)) } ?? ""
        switch why {
        case "MAX_TOKENS", "CONTINUATION": cut = true
        case "SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII", "RECITATION", "LANGUAGE", "ESCALATION", "IMAGE_SAFETY":
            throw BrainError("Gemini stopped its answer (\(why))" + said)
        case "PUP_LIMITED_DISABLED": throw BrainError("Google has limited this account" + said)
        // The model slipped. The same question often works the next time.
        case "MALFORMED_FUNCTION_CALL", "MALFORMED_RESPONSE", "UNEXPECTED_TOOL_CALL", "TOO_MANY_TOOL_CALLS", "MISSING_THOUGHT_SIGNATURE", "OTHER":
            throw BrainError("Gemini did not finish its answer (\(why))" + said, passing: true)
        default: break
        }
    }

    // MARK: Its own computer calls

    /// Docs and the service write the same names in two ways.
    private static func object(_ o: [String: Any], _ name: String, _ other: String) -> [String: Any]? {
        (o[name] ?? o[other]) as? [String: Any]
    }

    /// One call as Astro's lines. The names are those of Gemini 3.5 and later, then those of Gemini 3 Flash.
    /// The AI reads only the start of a refusal, so each reason is short.
    private func step(_ call: [String: Any]) -> String {
        guard let name = call["name"] as? String else { return NativeStep.refuse("step", "The call had no name.") }
        let args = call["args"] as? [String: Any] ?? [:]
        if let no = Self.objection(args) ?? Self.objection(call) { return NativeStep.refuse(name, no) }
        switch name {
        case "click", "click_at": return click(name, args) ?? noSpot(name)
        case "type":
            guard let text = args["text"] as? String else { return NativeStep.refuse(name, "It had no text.") }
            return typed(text, enter: args["press_enter"] as? Bool ?? false)
        case "type_text_at":
            guard let text = args["text"] as? String else { return NativeStep.refuse(name, "It had no text.") }
            guard let first = click(name, args) else { return noSpot(name) }
            // `clear_before_typing` is on unless the AI says no, so it does not show that the AI saw old text and wants it gone.
            // Nothing is cleared: too much text beside the old one can be put right, lost text can't.
            return first + typed(text, enter: args["press_enter"] as? Bool ?? true)
        case "press_key": return NativeStep.keys(Self.keys(args["key"]))
        case "hotkey", "key_combination": return NativeStep.keys(Self.keys(args["keys"]))
        case "scroll": return scroll(name, args, Self.number(args["magnitude_in_pixels"]) ?? 300)
        case "scroll_at": return scroll(name, args, Self.number(args["magnitude"]) ?? 800)
        case "scroll_document": return scroll(name, args, 1000)
        case "wait": return NativeStep.wait(Self.number(args["seconds"]) ?? 1)
        case "wait_5_seconds": return NativeStep.wait(5)
        case "take_screenshot", "open_web_browser", "move", "hover_at": return NativeStep.look()
        case "navigate":
            guard let url = args["url"] as? String, !url.isEmpty else { return NativeStep.refuse(name, "It had no address.") }
            return NativeStep.line(["do": "open_link", "url": url])
        case "search": return NativeStep.line(["do": "open_link", "url": "https://www.google.com/"])
        case "go_back": return NativeStep.keys(["cmd", "["])
        case "go_forward": return NativeStep.keys(["cmd", "]"])
        case "double_click", "triple_click", "middle_click", "right_click":
            return NativeStep.refuse(name, "Astro has only a single left click. Use the keyboard, a menu or a listed control.")
        case "drag_and_drop", "mouse_down", "mouse_up":
            return NativeStep.refuse(name, "Astro can't drag or hold the mouse. Use the keyboard, a menu or a listed control.")
        case "key_down", "key_up": return NativeStep.refuse(name, "Astro can't hold a key. Send the whole shortcut at once.")
        default: return NativeStep.refuse(name, "Astro does not know this call. Use a JSON line.")
        }
    }

    /// Google wants the user asked first, or the step not done at all. Any answer but a plain yes counts as no.
    private static func objection(_ o: [String: Any]) -> String? {
        guard let found = o["safety_decision"] ?? o["safetyDecision"] ?? o["safety_response"], !(found is NSNull) else { return nil }
        let decision = ((found as? [String: Any])?["decision"] as? String ?? found as? String ?? "").lowercased()
        switch decision {
        case "regular", "allowed": return nil
        case "require_confirmation": return "The user must agree first. Do this step as a JSON line with \"careful\":true."
        case "block", "blocked": return "Google's safety check blocked it. Do not try it another way. Tell the user with done."
        default: return "Its safety check gave no clear answer. Do this step as a JSON line with \"careful\":true."
        }
    }

    private func noSpot(_ name: String) -> String {
        NativeStep.refuse(name, picture == nil ? "There was no screenshot to click in. Use a listed control." : "It needs x and y from 0 to 999.")
    }

    /// Positions run from 0 to 999 across the picture, whatever its size. The docs divide by 1000.
    private func click(_ name: String, _ args: [String: Any]) -> String? {
        guard let picture, let x = Self.number(args["x"]), let y = Self.number(args["y"]),
              x >= 0, x < 1000, y >= 0, y < 1000 else { return nil }
        // `intent` is what the AI says about the click. Gemini 3 Flash says nothing, and then `Safety` knows it.
        let intent = (args["intent"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return NativeStep.click(x: (x * picture.width / 1000).rounded(.down), y: (y * picture.height / 1000).rounded(.down), target: intent)
    }

    private func typed(_ text: String, enter: Bool) -> String {
        guard enter else { return NativeStep.type(text) }
        return (text.isEmpty ? "" : NativeStep.type(text)) + NativeStep.keys(["return"])
    }

    /// Distances use the same 1000 steps as positions, so 1000 is one page.
    private func scroll(_ name: String, _ args: [String: Any], _ distance: Double) -> String {
        guard let direction = Action.Direction(rawValue: (args["direction"] as? String ?? "").lowercased()) else {
            return NativeStep.refuse(name, "direction is up, down, left or right.")
        }
        return NativeStep.scroll(direction, pages: distance / 1000)
    }

    /// One text such as "Control+A", or a list.
    private static func keys(_ value: Any?) -> [String] { value as? [String] ?? (value as? String).map { [$0] } ?? [] }

    private static func number(_ value: Any?) -> Double? {
        guard let n = (value as? NSNumber)?.doubleValue, n.isFinite else { return nil }
        return n
    }
}
