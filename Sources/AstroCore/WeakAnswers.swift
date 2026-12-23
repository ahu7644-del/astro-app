import Foundation

/// Clears an answer in JSON lines of what weaker AIs put around it, while it arrives:
/// thinking in tags, a list such as {"commands":[…]} around the steps, and {"action":{"do":…}} around one step.
/// Code fences and plain words need nothing, because `ObjectStream` skips them.
/// Inside a step nothing is changed, and a step leaves with the piece that completes it.
public struct AnswerCleaner {
    private enum Place {
        case text
        /// Inside a thinking tag of this name.
        case thinking(String)
        case object
        /// Between the steps of a list, with the number of open brackets.
        case list(Int)
        /// What follows a list in the object around it, with the number of open brackets.
        case rest(Int)
    }
    private static let tags = ["think", "thinking", "reasoning"]
    private static let limit = 50_000

    private var places: [Place] = [.text]
    /// What can't be judged yet: the beginning of a tag, or of an object.
    private var held = ""
    private var quoted = false, escaped = false
    // The object that is arriving.
    /// It is a step, so it goes on as it comes.
    private var passes = false
    private var depth = 0, brackets = 0
    /// The next string is a name, not a value.
    private var atName = true
    private var name = ""

    public init() {}

    public mutating func add(_ piece: String) -> String {
        var out = ""
        for c in piece.unicodeScalars { step(c, &out) }
        return out
    }

    /// The answer is over. A thought that never ended is dropped.
    public mutating func end() -> String {
        var rest = held
        if case .thinking = places[places.count - 1] { rest = "" }
        self = AnswerCleaner()
        return rest
    }

    private mutating func step(_ c: Unicode.Scalar, _ out: inout String) {
        switch places[places.count - 1] {
        case .text: text(c, &out)
        case .thinking(let tag):
            guard !held.isEmpty || c == "<" else { return }
            held.unicodeScalars.append(c)
            let close = "</" + tag + ">", so = held.lowercased()
            if so == close { held = ""; places.removeLast() } else if !close.hasPrefix(so) { held = c == "<" ? "<" : "" }
        case .object: object(c, &out)
        case .list(let open):
            if inString(c) { return }
            switch c {
            case "{": begin()
            case "[": places[places.count - 1] = .list(open + 1)
            case "]": if open == 1 { places.removeLast() } else { places[places.count - 1] = .list(open - 1) }
            default: break
            }
        case .rest(let open):
            if inString(c) { return }
            switch c {
            case "{", "[": places[places.count - 1] = .rest(open + 1)
            case "}", "]": if open == 1 { places.removeLast() } else { places[places.count - 1] = .rest(open - 1) }
            default: break
            }
        }
    }

    private mutating func text(_ c: Unicode.Scalar, _ out: inout String) {
        if !held.isEmpty {
            let before = held
            held.unicodeScalars.append(c)
            let so = held.lowercased()
            if let tag = Self.tags.first(where: { "<" + $0 + ">" == so }) {
                held = ""
                places.append(.thinking(tag))
                return
            }
            // An end without a beginning says nothing.
            if Self.tags.contains(where: { "</" + $0 + ">" == so }) { held = ""; return }
            if Self.tags.contains(where: { ("<" + $0 + ">").hasPrefix(so) || ("</" + $0 + ">").hasPrefix(so) }) { return }
            out += before
            held = ""
        }
        if c == "<" { held = "<" } else if c == "{" { begin() } else { out.unicodeScalars.append(c) }
    }

    private mutating func begin() {
        places.append(.object)
        held = "{"
        (passes, depth, brackets, atName, name) = (false, 1, 0, true, "")
    }

    /// Whether `c` belongs to a string, quotes included.
    private mutating func inString(_ c: Unicode.Scalar) -> Bool {
        guard quoted else { quoted = c == "\""; return quoted }
        if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { quoted = false }
        return true
    }

    private mutating func object(_ c: Unicode.Scalar, _ out: inout String) {
        if passes { out.unicodeScalars.append(c) } else { held.unicodeScalars.append(c) }
        let isOutermost = depth == 1 && brackets == 0
        let began = !quoted
        if inString(c) {
            if isOutermost, atName { if began { name = "" } else if quoted { name.unicodeScalars.append(c) } }
            return
        }
        switch c {
        case ":" where isOutermost && atName:
            atName = false
            if name == "do", !passes { out += held; held = ""; passes = true }
        case "," where isOutermost: atName = true
        case "[":
            // With "careful" before it the object waits until it is whole, so that the word reaches every step.
            if isOutermost, !atName, !passes, ["commands", "actions"].contains(name), !held.contains("\"careful\"") {
                held = ""
                places[places.count - 1] = .rest(1)
                places.append(.list(1))
                return
            }
            brackets += 1
        case "]": brackets = max(brackets - 1, 0)
        case "{": depth += 1
        case "}":
            depth -= 1
            guard depth == 0 else { break }
            if !passes { out += Self.unwrapped(held) }
            held = ""
            places.removeLast()
            if places.count > 1 { out += "\n" }
        default: break
        }
        if held.utf8.count > Self.limit { out += held; held = ""; passes = true }
    }

    /// The step inside a whole object that is none itself. "careful" on the outside counts for the inside.
    private static func unwrapped(_ json: String) -> String {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any], o["do"] == nil else { return json }
        let careful = o["careful"] as? Bool ?? false
        func line(_ step: [String: Any]) -> String {
            var s = step
            if careful { s["careful"] = true }
            return NativeStep.line(s)
        }
        for n in ["action", "command"] {
            if let step = o[n] as? [String: Any], step["do"] is String { return line(step) }
        }
        for n in ["commands", "actions"] {
            if let steps = o[n] as? [[String: Any]] { return steps.map(line).joined() }
        }
        return json
    }
}
