import Foundation
import ImageIO

/// How an AI tells Astro what to do.
public enum DriveMode: String, Codable, Sendable {
    /// Astro's own JSON lines. Works with every AI.
    case lines
    /// The service's own computer use, translated into the same JSON lines.
    case native
}

/// How long the AI is asked to think, as this service writes it.
public enum ThinkingSetting: String, Codable, Sendable {
    case effort
    /// The service or the model refused the setting, so it is left out.
    case none
}

/// The format one kind of service speaks. It builds the question and reads the answer.
/// Nothing in here acts: every step leaves as a JSON line and goes through `CommandParser`, `Safety` and the log like any other.
public protocol AIFormat: Sendable {
    /// The path after the base address, such as "/messages".
    func path(model: String, streams: Bool) -> String
    func headers(key: String) -> [String: String]
    func body(for q: BrainRequest, model: String, drive: DriveMode, thinking: ThinkingSetting, streams: Bool) -> [String: Any]
    func reader(drive: DriveMode, picture: PictureSize?) -> any AnswerReader
}

/// Reads one answer. The words it returns are plain text or JSON lines, each line ending with "\n".
public protocol AnswerReader {
    /// One event of a streamed answer, already decoded.
    mutating func read(event o: [String: Any]) throws -> String?
    /// A whole answer that did not come as a stream.
    mutating func read(whole o: [String: Any]) throws -> String?
    /// The answer is over. Anything held back comes now.
    mutating func end() throws -> String?
}

/// The size of a picture in pixels.
public struct PictureSize: Equatable, Sendable {
    public let width: Double, height: Double
    public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }
    /// Read from the picture itself. Nil when it is not one.
    public init?(of data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else { return nil }
        self.init(width: w, height: h)
    }
}

/// Steps from a service's own computer use, written as Astro's JSON lines.
public enum NativeStep {
    /// What a click is about when the AI did not say. `Safety` asks the user unless it knows the control under it.
    public static let unnamedSpot = "a spot the AI did not name"

    /// Told to an AI that drives with its own computer tool, after Astro's usual instructions.
    public static let instructions = """
    You also have your own computer tool. In this mode it replaces "click", "type", "keys" and "scroll":
    - Use the computer tool for the mouse and the keyboard. It works in the newest screenshot, which is always in the last message. Never ask for another screenshot first.
    - Everything else stays a JSON line in your text: open_app, open_link, press, focus, wait, note, listen, say and done. For a control in the list, a "press" line is safer and quicker than a click.
    - For anything that sends, buys, deletes, shares or cannot be undone, use a JSON line with "careful":true, never the computer tool.
    - This is a Mac: shortcuts use cmd, not ctrl.
    - There is no double click, right click, drag or holding a key. Use the keyboard or a listed control.
    - Finish with a "done" line.
    """

    public static func click(x: Double, y: Double, target: String? = nil) -> String {
        line(["do": "click", "x": x, "y": y, "target": target.flatMap { $0.isEmpty ? nil : $0 } ?? unnamedSpot])
    }
    public static func type(_ text: String) -> String { text.isEmpty ? look() : line(["do": "type", "text": text]) }
    /// `keys` as any service writes them, such as ["CTRL", "S"] or "super+Return".
    public static func keys(_ keys: [String]) -> String {
        guard let k = combo(keys) else { return refuse("key", "Astro does not know the keys \(keys.joined(separator: "+").prefix(40)).") }
        return line(["do": "keys", "keys": k])
    }
    public static func scroll(_ direction: Action.Direction, pages: Double) -> String {
        line(["do": "scroll", "direction": direction.rawValue, "pages": min(max(pages.isFinite ? pages : 1, 0.1), 10)])
    }
    public static func wait(_ seconds: Double) -> String { line(["do": "wait", "seconds": min(max(seconds.isFinite ? seconds : 1, 0), 5)]) }
    /// Every round begins with a new screenshot, so asking for one only ends this round.
    public static func look() -> String { wait(0.1) }
    /// The parser turns this down before anything happens, and the AI reads why.
    public static func refuse(_ name: String, _ why: String) -> String { line(["do": "cannot " + name, "why": why]) }

    /// One line, with the keys in a fixed order so that it can be compared.
    public static func line(_ o: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: d, as: UTF8.self) + "\n"
    }

    /// The combination as Astro writes it, or nil when a part of it is unknown.
    static func combo(_ keys: [String]) -> String? {
        let parts = keys.flatMap { k -> [String] in
            let t = k.trimmingCharacters(in: .whitespaces)
            return t == "+" ? ["+"] : t.split(separator: "+").map { String($0) }
        }.map { $0.lowercased().replacingOccurrences(of: "_", with: "") }
        let modifiers = ["cmd": "cmd", "command": "cmd", "super": "cmd", "meta": "cmd", "win": "cmd", "superl": "cmd", "superr": "cmd", "ctrl": "ctrl", "control": "ctrl", "controll": "ctrl",
                         "alt": "opt", "option": "opt", "opt": "opt", "altl": "opt", "shift": "shift", "shiftl": "shift", "shiftr": "shift"]
        let named = ["return": "return", "enter": "return", "kpenter": "return", "escape": "escape", "esc": "escape", "tab": "tab", "space": "space", "spacebar": "space",
                     "backspace": "delete", "delete": "forwarddelete", "del": "forwarddelete", "forwarddelete": "forwarddelete", "home": "home", "end": "end",
                     "pageup": "pageup", "prior": "pageup", "pgup": "pageup", "pagedown": "pagedown", "next": "pagedown", "pgdn": "pagedown",
                     "up": "up", "down": "down", "left": "left", "right": "right", "arrowup": "up", "arrowdown": "down", "arrowleft": "left", "arrowright": "right",
                     "plus": "+", "minus": "-", "equal": "=", "comma": ",", "period": ".", "slash": "/"]
        guard let last = parts.last, modifiers[last] == nil else { return nil }
        let mods = parts.dropLast().map { modifiers[$0] }
        guard !mods.contains(nil) else { return nil }
        let key: String
        if let n = named[last] { key = n } else if last.count == 1 { key = last } else if last.hasPrefix("f"), let n = Int(last.dropFirst()), (1...12).contains(n) { key = last } else { return nil }
        // `KeyCombo` splits at "+", so that key can't be written.
        return key == "+" ? nil : (mods.compactMap { $0 } + [key]).joined(separator: "+")
    }
}
