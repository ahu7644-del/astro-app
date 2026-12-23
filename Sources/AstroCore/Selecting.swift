import Foundation

/// How much text the keys of this request have selected, as far as keys can tell.
struct Selecting {
    private var all = false
    private var letters = 0, words = 0, lines = 0, paragraphs = 0

    mutating func follow(_ action: Action) {
        switch action {
        case .scroll, .wait: break
        case .menu(let path):
            let item = path.last?.lowercased() ?? ""
            if item == "select all" { self = Selecting(); all = true } else if !["copy", "bold", "italic", "underline"].contains(item) { self = Selecting() }
        case .keys(let k):
            if k == KeyCombo("a", [.command]) { self = Selecting(); all = true }
            // These leave the selection as it is.
            else if k.modifiers == [.command], ["c", "b", "i", "u", "s"].contains(k.key) { break }
            else if k.modifiers.contains(.shift), let step = Self.steps[k.key] { extend(step, k.modifiers) }
            else { self = Selecting() }
        default: self = Selecting()
        }
    }

    private enum Step { case side, line, far }
    private static let steps: [String: Step] = ["left": .side, "right": .side, "up": .line, "down": .line, "home": .far, "end": .far, "pageup": .far, "pagedown": .far]

    private mutating func extend(_ step: Step, _ mods: Set<KeyCombo.Modifier>) {
        switch step {
        case .far: all = true
        case .line: if mods.contains(.command) { all = true } else if mods.contains(.option) { paragraphs += 1 } else { lines += 1 }
        // With the command key it goes to the end of the line.
        case .side: if mods.contains(.command) { lines += 1 } else if mods.contains(.option) { words += 1 } else { letters += 1 }
        }
    }

    /// Whether this may be the whole text. A word or a line of a longer one is a normal correction.
    func covers(_ text: String) -> Bool {
        let rows = text.split(whereSeparator: \.isNewline).count
        return all || letters >= text.count || words >= text.split(whereSeparator: \.isWhitespace).count || max(lines, paragraphs) >= rows
    }

    /// Whether this step puts something in place of the selected text, or nothing.
    static func replaces(_ action: Action, in scene: Scene) -> Bool {
        switch action {
        case .type: return true
        case .menu(let path):
            let item = path.last?.lowercased() ?? ""
            return ["cut", "delete", "clear"].contains(item) || item.hasPrefix("paste")
        case .keys(let k):
            let isPlain = k.modifiers.isDisjoint(with: [.command, .control])
            switch k.key {
            case "delete", "forwarddelete": return true
            case "x": return isPlain || k.modifiers == [.command]
            case "v": return isPlain || k.modifiers.contains(.command)
            case "h", "d": return isPlain || k.modifiers == [.control]
            case "return", "space": return isPlain
            // On a web page it only goes to the next field.
            case "tab": return k.modifiers.isEmpty && !Privacy.isBrowser(scene.bundleID)
            default: return isPlain && k.key.count == 1
            }
        default: return false
        }
    }
}
