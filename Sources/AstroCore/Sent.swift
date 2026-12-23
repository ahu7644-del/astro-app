import Foundation

/// What went out in this request, and to whom, as far as the screen tells. The same words may go to two people, but to nobody twice.
struct Sent {
    /// `chat` is what was opened last. It is empty when nobody knows, and then the window may name it.
    struct Place: Equatable {
        var app = "", window = "", chat = ""
        var name: String { chat.isEmpty ? window : chat }
    }
    private var all: [(place: Place, text: String)] = []
    var isEmpty: Bool { all.isEmpty }

    mutating func add(_ text: String, at place: Place) { all.append((place, text)) }

    /// Whether this text went to the same place before. In doubt it did. `people` are the names in the request.
    /// `behindItself`: also when it was typed again behind the first one.
    func has(_ text: String, at new: Place, people: [String], behindItself: Bool) -> Bool {
        let olds = all.filter { $0.place.app == new.app && (behindItself ? Self.repeats($0.text, in: text) : $0.text == text) }.map(\.place)
        guard !olds.isEmpty else { return false }
        let known = Self.named(new.name, people)
        if !known.isEmpty {
            // One that nobody can place may have gone to this person, unless there are more people than messages.
            return olds.contains { !Self.named($0.name, people).isDisjoint(with: known) } || (olds.contains { Self.named($0.name, people).isEmpty } && olds.count >= people.count)
        }
        if olds.contains(where: { Self.isSame($0.name, new.name) }) { return true }
        if olds.allSatisfy({ $0.window != new.window }) { return false }
        return people.isEmpty ? new.chat.isEmpty || olds.contains { $0.chat.isEmpty } : olds.count >= people.count
    }

    /// The people of the request whose names are in this text.
    static func named(_ text: String, _ people: [String]) -> Set<String> {
        let words = Set(Speech.words(text))
        return Set(people.map { $0.lowercased() }.filter(words.contains))
    }

    /// "Sam" and "Sam Miller" are one chat.
    static func isSame(_ a: String, _ b: String) -> Bool {
        let a = Set(Speech.words(a)), b = Set(Speech.words(b))
        return a == b || (!a.isEmpty && !b.isEmpty && (a.isSubset(of: b) || b.isSubset(of: a)))
    }

    private static func repeats(_ one: String, in text: String) -> Bool {
        guard !one.isEmpty else { return false }
        var rest = text[...]
        while rest.hasPrefix(one) { rest = rest.dropFirst(one.count) }
        return rest.isEmpty
    }
}
