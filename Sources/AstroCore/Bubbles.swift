import CoreGraphics
import Foundation

/// One thing the AI tells the user.
public struct Card: Equatable, Sendable {
    public static let most = 4
    public var title: String, text: String
    /// The control it is about, and where that is on the screen.
    public var near: Int?, frame: CGRect?
    /// Whether that control gets a ring.
    public var circle: Bool
    /// What else is on the screen, so the card finds an empty spot.
    public var busy: [CGRect] = []

    public init(title: String = "", text: String = "", near: Int? = nil, frame: CGRect? = nil, circle: Bool = false) {
        (self.title, self.text, self.near, self.frame, self.circle) = (title, text, near, frame, circle)
    }

    /// The cards of a "say" object. Empty ones and more than four are left out.
    static func read(_ o: [String: Any]) -> [Card] {
        let cards = o["cards"] as? [[String: Any]] ?? []
        let all = (cards.count < most ? [o] : []) + cards
        return Array(all.compactMap { c in
            let title = c["title"] as? String ?? "", text = c["text"] as? String ?? ""
            return title.isEmpty && text.isEmpty ? nil : Card(title: String(title.prefix(120)), text: String(text.prefix(4000)), near: (c["near"] as? NSNumber).flatMap { Int(exactly: $0.doubleValue) }, circle: c["circle"] as? Bool ?? false)
        }.prefix(most))
    }
}

/// Reads the words of a "say" while they still arrive. Every other command waits until it is complete.
public enum LiveText {
    public static func cards(_ open: String) -> [Card]? {
        // A long text that Astro types is not read again and again.
        if let r = open.prefix(80).range(of: #"^\{\s*"do"\s*:\s*"[^"]*""#, options: .regularExpression), !open[r].hasSuffix("\"say\"") { return nil }
        guard let json = close(open), let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any], o["do"] as? String == "say" else { return nil }
        let cards = Card.read(o)
        return cards.isEmpty ? nil : cards
    }

    /// Ends an unfinished object at the last spot where that is possible.
    static func close(_ open: String) -> String? {
        let all = Array(open.unicodeScalars)
        guard all.first == "{" else { return nil }
        var closers: [Unicode.Scalar] = [], good = 0, goodClosers: [Unicode.Scalar] = []
        var i = 0, isName = false
        func whole(_ n: Int, _ ends: [Unicode.Scalar]) -> String { String(String.UnicodeScalarView(all.prefix(n) + ends.reversed())) }
        while i < all.count {
            let c = all[i]
            i += 1
            switch c {
            case "{", "[":
                closers.append(c == "{" ? "}" : "]")
                isName = c == "{"
                (good, goodClosers) = (i, closers)
            case "}", "]":
                guard closers.popLast() == c else { return nil }
                (good, goodClosers) = (i, closers)
            case ",":
                (good, goodClosers) = (i - 1, closers)
                isName = closers.last == "}"
            case ":": isName = false
            case "\"":
                let start = i
                while i < all.count, all[i] != "\"" { i += all[i] == "\\" ? 2 : 1 }
                if i < all.count {
                    i += 1
                    if !isName { (good, goodClosers) = (i, closers) }
                } else if !isName {
                    return whole(start, []) + held(all[start...]) + "\"" + String(String.UnicodeScalarView(goodClosers.reversed()))
                }
            default: break
            }
        }
        return whole(good, goodClosers)
    }

    /// The text of an open string without its last character, which may still become another one:
    /// a half escape, half an emoji, or a letter that gets its accent next.
    private static func held(_ text: ArraySlice<Unicode.Scalar>) -> String {
        var text = text
        // From the last backslash that begins an escape.
        var i = text.startIndex, last: (at: Int, length: Int)?
        while i < text.endIndex {
            guard text[i] == "\\" else { i += 1; continue }
            let length = i + 1 < text.endIndex && text[i + 1] == "u" ? 6 : 2
            last = (i, length)
            i += length
        }
        if let last, last.at + last.length > text.endIndex { text = text[..<last.at] }
        guard let s = (try? JSONSerialization.jsonObject(with: Data("[\"\(trimHalf(text))\"]".utf8))) as? [String], let shown = s.first?.dropLast(),
              let d = try? JSONSerialization.data(withJSONObject: [String(shown)]) else { return "" }
        return String(String(decoding: d, as: UTF8.self).dropFirst(2).dropLast(2))
    }

    /// Leaves out the first half of a character that is written as two escapes.
    private static func trimHalf(_ text: ArraySlice<Unicode.Scalar>) -> String {
        let s = String(String.UnicodeScalarView(text))
        guard let r = s.range(of: #"\\u[dD][89abAB][0-9a-fA-F]{2}$"#, options: .regularExpression) else { return s }
        return String(s[..<r.lowerBound])
    }
}

/// How long text stays on the screen.
public enum Reading {
    public static func seconds(_ text: String) -> Double {
        var words = 0
        // Counts words in languages without spaces too.
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        return max(6, 2 + Double(words) / 3)
    }
}

/// Finds places for bubbles. All frames count from the top left corner of the main display.
public enum Placement {
    public static let width = 340.0, gap = 10.0, tallest = 340.0
    /// From a card to what it is about: room for an arrow. And from the card's top to the middle of its first line.
    public static let reach = 62.0, firstLine = 18.0
    /// Longer text scrolls inside its card, which never gets lower than this.
    public static let least = 90.0

    public struct Item: Equatable, Sendable {
        public enum Place: Equatable, Sendable {
            case underBar, besideWindow, beside(CGRect)
            /// Near a thing, where little else is covered, with an arrow to it.
            case about(CGRect)
        }
        public var size: CGSize, place: Place
        /// Whether it may get lower and scroll. A question never does, so its buttons are always there.
        public var squeezes: Bool
        public init(size: CGSize, place: Place, squeezes: Bool = true) { (self.size, self.place, self.squeezes) = (size, place, squeezes) }
        var least: Double { squeezes ? min(size.height, Placement.least) : size.height }
    }

    public struct Room: Equatable, Sendable {
        /// The free part of each display, without menu bar, Dock and notch.
        public var displays: [CGRect]
        public var bar: CGRect
        /// The window in front.
        public var window: CGRect?
        /// Never covered: the field in use and the control Astro is about to press.
        public var clear: [CGRect]
        /// Better not covered: the other controls and texts.
        public var busy: [CGRect]
        public init(displays: [CGRect], bar: CGRect, window: CGRect? = nil, clear: [CGRect] = [], busy: [CGRect] = []) { (self.displays, self.bar, self.window, self.clear, self.busy) = (displays, bar, window, clear, busy) }

        func display(of r: CGRect) -> CGRect? {
            func shared(_ d: CGRect) -> Double { let i = d.intersection(r); return i.isNull ? 0 : i.width * i.height }
            return displays.max { shared($0) < shared($1) }.flatMap { shared($0) > 0 ? $0 : nil }
        }
    }

    /// A question sits beside a button or a field. Next to something that fills the screen there is no place.
    public static func isSmall(_ control: CGRect, in displays: [CGRect]) -> Bool {
        guard let d = Room(displays: displays, bar: .zero).display(of: control) else { return false }
        return control.width * control.height < 0.2 * d.width * d.height
    }

    /// A place for each item, in their order.
    public static func place(_ items: [Item], in room: Room) -> [CGRect] {
        let usual = place(items, in: room, split: false)
        func isGood(_ all: [CGRect]) -> Bool {
            all.enumerated().allSatisfy { i, r in
                room.displays.contains { $0.contains(r) } && !(all[(i + 1)...] + room.clear + [room.bar]).contains(where: r.intersects)
            }
        }
        // Cards leave their column only when that means nothing gets covered.
        if isGood(usual) { return usual }
        let split = place(items, in: room, split: true)
        return isGood(split) ? split : usual
    }

    private static func place(_ items: [Item], in room: Room, split: Bool) -> [CGRect] {
        guard let first = room.displays.first else { return items.map { CGRect(origin: .zero, size: $0.size) } }
        let home = room.display(of: room.bar) ?? first
        let underBar = Spot(area: home, x: room.bar.midX, y: room.bar.maxY + gap, middle: true)
        var placed = [CGRect?](repeating: nil, count: items.count)
        func put(_ which: [Int], _ spots: [Spot], _ display: CGRect, off: [CGRect] = []) {
            guard !which.isEmpty else { return }
            let taken = [room.bar] + placed.compactMap { $0 } + off
            for (i, r) in zip(which, column(which.map { items[$0] }, spots, display, taken: taken, clear: room.clear, split: split)) { placed[i] = r }
        }
        // What needs an answer gets the best place.
        put(items.indices.filter { items[$0].place == .underBar }, [underBar], home)
        for i in items.indices {
            guard case .beside(let c) = items[i].place else { continue }
            guard let area = room.display(of: c) else { put([i], [underBar], home); continue }
            let s = items[i].size
            put([i], [Spot(area: area, x: c.maxX + gap, y: c.minY), Spot(area: area, x: c.minX - gap - s.width, y: c.minY),
                      Spot(area: area, x: c.midX, y: c.maxY + gap, middle: true), Spot(area: area, x: c.midX, y: c.minY - gap - s.height, middle: true)], area)
        }
        // Things that fill the screen have no place next to them.
        let about = items.indices.compactMap { i -> (item: Int, thing: CGRect)? in
            guard case .about(let c) = items[i].place, isSmall(c, in: room.displays) else { return nil }
            return (i, c)
        }.sorted { $0.thing.minY < $1.thing.minY }
        var edges: [Double] = []
        for (i, c) in about {
            guard let area = room.display(of: c) else { continue }
            put([i], around(c, items[i].size, area, edges, room.busy), area, off: about.map(\.thing))
            if let r = placed[i] { edges.append(r.minX) }
        }
        let rest = items.indices.filter { i in
            if case .about = items[i].place { return !about.contains { $0.item == i } }
            return items[i].place == .besideWindow
        }
        var spots: [Spot] = []
        if let w = room.window, let area = room.display(of: w) {
            let total = rest.reduce(-gap) { $0 + items[$1].size.height + gap }
            let y = max(area.minY + gap, min(w.minY, area.maxY - gap - total))
            spots = [Spot(area: area, x: w.maxX + gap, y: y), Spot(area: area, x: w.minX - gap - width, y: y)]
        }
        put(rest, spots + [underBar], home)
        return placed.map { $0 ?? .zero }
    }

    private struct Spot { var area: CGRect, x: Double, y: Double, middle = false }

    /// Spots near a thing, the emptiest first. Cards about things below each other share their left edge if they can.
    private static func around(_ c: CGRect, _ size: CGSize, _ area: CGRect, _ edges: [Double], _ busy: [CGRect]) -> [Spot] {
        let w = min(size.width, area.width - 2 * gap), h = size.height
        func inside(_ v: Double, _ a: Double, _ b: Double) -> Double { max(min(v, b), a) }
        let y = inside(c.midY - firstLine, area.minY + gap, area.maxY - gap - h), x = inside(c.midX, area.minX + gap + w / 2, area.maxX - gap - w / 2)
        let shared = edges.filter { $0 >= c.maxX + gap && $0 <= c.maxX + 260 || $0 + w <= c.minX - gap && $0 + w >= c.minX - 260 }.map { Spot(area: area, x: $0, y: y) }
        let spots = shared + [reach, gap, 2.2 * reach].flatMap { d in
            [Spot(area: area, x: c.maxX + d, y: y), Spot(area: area, x: c.minX - d - w, y: y),
             Spot(area: area, x: x, y: c.maxY + d, middle: true), Spot(area: area, x: x, y: c.minY - d - h, middle: true)]
        }
        // Whatever the thing is in, like a list or the window, does not count.
        let others = busy.filter { !$0.contains(CGPoint(x: c.midX, y: c.midY)) }
        func covered(_ s: Spot) -> Int {
            let r = CGRect(x: s.middle ? s.x - w / 2 : s.x, y: s.y, width: w, height: h)
            return Int((8 * others.reduce(0.0) { let i = $1.intersection(r); return $0 + (i.isNull ? 0 : i.width * i.height) } / max(w * h, 1)).rounded())
        }
        return spots.enumerated().map { (covered($1), $0, $1) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    /// Puts sizes under each other at the first good spot, or wherever they cover the least.
    private static func column(_ items: [Item], _ wanted: [Spot], _ display: CGRect, taken: [CGRect], clear: [CGRect], split: Bool) -> [CGRect] {
        let sizes = items.map(\.size), lows = items.map(\.least)
        let blocked = taken + clear, wide = sizes.map(\.width).max()!, total = sizes.reduce(0) { $0 + $1.height }
        let gaps = gap * Double(sizes.count - 1)
        /// The rectangles at a spot, made lower to fit above what is in the way below. Nil when that is not possible.
        func at(_ s: Spot, over: Bool = false) -> [CGRect]? {
            let w = min(wide, s.area.width - 2 * gap)
            var left = s.middle ? s.x - w / 2 : s.x, top = s.y
            if s.middle || over { left = min(max(left, s.area.minX + gap), s.area.maxX - gap - w) }
            if over { top = max(min(top, s.area.maxY - gap - gaps - lows.reduce(0, +)), s.area.minY + gap) }
            guard left >= s.area.minX, left + w <= s.area.maxX, top >= s.area.minY else { return nil }
            let below = over ? [] : blocked.filter { $0.minX < left + w && $0.maxX > left }.sorted { $0.minY < $1.minY }.filter {
                guard $0.minY < top + lows[0] + gap else { return true }
                // It begins below what is in the way here.
                top = max(top, $0.maxY + gap)
                return false
            }
            let room = min(s.area.maxY, below.map(\.minY).min() ?? .infinity) - gap - top - gaps
            guard over || room >= lows.reduce(0, +) else { return nil }
            var heights = sizes.map { Double($0.height) }
            // The tallest ones give way first.
            while case let much = heights.reduce(0, +) - room, much > 0.5 {
                let can = heights.indices.filter { heights[$0] > lows[$0] + 0.01 }
                guard let most = can.map({ heights[$0] }).max() else { break }
                let tall = can.filter { heights[$0] == most }, next = can.map { heights[$0] }.filter { $0 < most }.max() ?? 0
                for i in tall { heights[i] = max(next, most - much / Double(tall.count), lows[i]) }
            }
            return zip(sizes, heights).map { size, h in
                defer { top += h + gap }
                let own = min(size.width, w)
                return CGRect(x: s.middle ? left + (w - own) / 2 : left, y: top, width: own, height: h)
            }
        }
        func shown(_ r: [CGRect]) -> Double { r.reduce(0) { $0 + $1.height } }
        for s in wanted { if let r = at(s), shown(r) >= 0.6 * total { return r } }
        if split {
            // Next to anything that is in the way, as high as possible.
            let ys = [display.minY + gap] + blocked.map { $0.maxY + gap }
            let xs = [display.minX + gap, display.maxX - gap - wide] + blocked.flatMap { [$0.maxX + gap, $0.minX - gap - wide] }
            let free = xs.flatMap { x in ys.compactMap { at(Spot(area: display, x: x, y: $0)) } }
            if let most = free.map(shown).max() {
                return free.filter { shown($0) > most - 1 }.min { ($0[0].minY, $0[0].minX) < ($1[0].minY, $1[0].minX) }!
            }
            // One by one. If the first ones take too much, all get low, and then nobody gets a favorite spot.
            for (low, spots) in items.count > 1 ? [(false, wanted), (true, wanted), (true, [])] : [] {
                var each: [CGRect] = []
                for var i in items {
                    if low { i.size.height = i.least }
                    each += column([i], spots, display, taken: taken + each, clear: clear, split: true)
                }
                if !each.indices.contains(where: { i in (blocked + each[..<i]).contains(where: each[i].intersects) }) { return each }
            }
            // No use: this fits nowhere, so the usual places are taken.
            return items.map { _ in .infinite }
        }
        // Anywhere free, from the top right.
        var best: [CGRect]?
        for y in stride(from: display.minY + gap, to: display.maxY, by: 20) {
            for x in stride(from: display.maxX - gap - min(wide, display.width - 2 * gap), through: display.minX, by: -20) {
                guard let r = at(Spot(area: display, x: x, y: y)), shown(r) > (best.map(shown) ?? 0) + 1 else { continue }
                best = r
                if shown(r) >= total - 1 { return r }
            }
        }
        if let best { return best }
        // Something gets covered. A small button counts as much as a big field, and Astro's own things count most.
        let corners = [display.minX, display.midX - wide / 2, display.maxX - wide].flatMap { x in stride(from: display.minY, to: display.maxY, by: 40).map { Spot(area: display, x: x, y: $0) } }
        func cost(_ r: [CGRect]) -> Double {
            func covered(_ b: CGRect) -> Double { r.reduce(0) { let i = $1.intersection(b); return $0 + (i.isNull ? 0 : i.width * i.height / max(b.width * b.height, 1)) } }
            return clear.reduce(0) { $0 + covered($1) } + 10 * taken.reduce(0) { $0 + covered($1) }
        }
        let near = wanted.compactMap { at($0, over: true) }, all = near + corners.compactMap { at($0, over: true) }
        guard let least = all.min(by: { cost($0) < cost($1) }) else { return sizes.map { CGRect(origin: display.origin, size: $0) } }
        // Hardly better is no reason to go where nobody looks.
        return near.first { cost($0) <= cost(least) + 0.25 } ?? least
    }
}

/// One bubble on the screen.
public struct Bubble: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case progress, question, problem, answer }
    public let id: Int, kind: Kind
    public var title = "", text = ""
    /// The control it sits next to, whether that gets a ring, and what else is on the screen there.
    public var near: CGRect?, circle = false, busy: [CGRect] = []
    /// What its button does, next to the text.
    public enum Offer: Sendable { case allow, settings }
    public var offer: Offer?
    /// More text is on its way.
    public var arriving = false
    public var pinned = false

    /// One sentence, which fits in a pill under the bar.
    public var isShort: Bool { title.isEmpty && text.count <= 90 && !text.contains(where: \.isNewline) }
    /// All its words, for copying and for VoiceOver.
    public var words: String { [title, text].filter { !$0.isEmpty }.joined(separator: "\n") }
}

/// What Astro says right now, and for how long. Kept in memory only.
public struct Board: Sendable {
    public private(set) var bubbles: [Bubble] = []
    /// The newest answer, for "Show last answer".
    public private(set) var last: [Card] = []
    /// Seconds each bubble still has. One without stays.
    private var time: [Int: Double] = [:]
    /// They make room for a new result, whatever the user does.
    private var leaving: Set<Int> = []
    /// The cards of the newest request, and those of them that are still arriving.
    private var current: [Int] = [], live: [Int] = []
    private var isFresh = true
    private var next = 10
    private static let progressID = 0, questionID = 1

    public init() {}

    /// Something counts down.
    public var isTiming: Bool { !time.isEmpty }

    /// A new request. Its first answer takes the place of the old ones.
    public mutating func begin() {
        settle()
        isFresh = true
        remove { $0.kind == .problem }
    }

    /// The line under the bar. It replaces itself.
    public mutating func progress(_ text: String?, for seconds: Double? = nil) {
        one(Self.progressID, .progress, text)
        time[Self.progressID] = text == nil ? nil : seconds
    }

    /// `near` is the control it is about.
    public mutating func ask(_ text: String?, near: CGRect? = nil) {
        one(Self.questionID, .question, text)
        if let i = bubbles.firstIndex(where: { $0.id == Self.questionID }) { bubbles[i].near = near }
    }

    private mutating func one(_ id: Int, _ kind: Bubble.Kind, _ text: String?) {
        guard let text, !text.isEmpty else { return remove { $0.id == id } }
        if let i = bubbles.firstIndex(where: { $0.id == id }) { bubbles[i].text = text } else {
            var b = Bubble(id: id, kind: kind)
            b.text = text
            // What needs an answer or tells what goes on is nearest to the bar.
            bubbles.insert(b, at: kind == .progress ? 0 : bubbles.prefix { $0.kind == .progress }.count)
        }
    }

    public mutating func problem(_ title: String, help: String, offer: Bubble.Offer? = nil) {
        settle()
        remove { $0.kind == .problem }
        var b = Bubble(id: next, kind: .problem)
        (b.title, b.text, b.offer) = (title, help, offer)
        next += 1
        bubbles.insert(b, at: bubbles.prefix { [.progress, .question].contains($0.kind) }.count)
        time[b.id] = Reading.seconds(title + " " + help) + 2
    }

    /// Cards of the running request, while they arrive and when they are whole.
    public mutating func answer(_ cards: [Card], whole: Bool) {
        // An answer that broke off, or that came out shorter than its first try.
        if cards.count < live.count {
            let dropped = Set(live.suffix(live.count - cards.count))
            live.removeAll(where: dropped.contains)
            current.removeAll(where: dropped.contains)
            remove { dropped.contains($0.id) }
        }
        if cards.isEmpty { return }
        if isFresh {
            isFresh = false
            current = []
            for (i, b) in bubbles.filter({ $0.kind == .answer && !$0.pinned }).enumerated() { leaving.insert(b.id); time[b.id] = 0.15 * Double(i + 1) }
        }
        for (i, card) in cards.prefix(Card.most).enumerated() {
            if i >= live.count {
                live.append(next)
                current.append(next)
                bubbles.append(Bubble(id: next, kind: .answer))
                next += 1
            }
            guard let at = bubbles.firstIndex(where: { $0.id == live[i] }) else { continue }
            (bubbles[at].title, bubbles[at].text, bubbles[at].near, bubbles[at].circle, bubbles[at].busy) = (card.title, card.text, card.frame, card.circle, card.busy)
            bubbles[at].arriving = !whole && i == cards.count - 1
        }
        if whole { settle() }
    }

    /// Nothing more is coming for what is on the screen.
    public mutating func settle() {
        for i in bubbles.indices { bubbles[i].arriving = false }
        guard !live.isEmpty else { return }
        for id in live {
            guard let b = bubbles.first(where: { $0.id == id }) else { continue }
            // Said before, or the same card with newer text.
            let (all, new) = (current, live)
            if bubbles.contains(where: { $0.id != id && all.contains($0.id) && $0.title == b.title && $0.text == b.text }) { remove { $0.id == id } }
            else if !b.title.isEmpty { remove { $0.id != id && !$0.pinned && all.contains($0.id) && !new.contains($0.id) && $0.title == b.title && b.text.hasPrefix($0.text) } }
        }
        live = []
        let open = Set(bubbles.map(\.id))
        current.removeAll { !open.contains($0) }
        for id in current.dropLast(Card.most) where bubbles.contains(where: { $0.id == id && !$0.pinned }) { leaving.insert(id); time[id] = 0 }
        let cards = current.suffix(Card.most).compactMap { id in bubbles.first { $0.id == id } }
        if !cards.isEmpty { last = cards.map { Card(title: $0.title, text: $0.text) } }
        // They are read one after another.
        var words = ""
        for b in cards { words += b.title + " " + b.text + "\n"; if !b.pinned { time[b.id] = Reading.seconds(words) } }
    }

    /// Lets time pass. `paused` while the mouse is over a bubble, or the user talks or waits for Astro.
    public mutating func tick(_ seconds: Double, paused: Bool) {
        for (id, left) in time where leaving.contains(id) || id == Self.progressID || !paused { time[id] = left - seconds }
        let over = time.filter { $0.value <= 0 }.keys
        if !over.isEmpty { remove { over.contains($0.id) } }
    }

    /// The user closes a bubble. A question goes away with an answer only.
    public mutating func close(_ id: Int) { remove { $0.id == id && $0.kind != .question } }

    public mutating func pin(_ id: Int) {
        guard let i = bubbles.firstIndex(where: { $0.id == id }), bubbles[i].kind != .question else { return }
        bubbles[i].pinned.toggle()
        leaving.remove(id)
        time[id] = bubbles[i].pinned ? nil : Reading.seconds(bubbles[i].title + " " + bubbles[i].text)
    }

    public mutating func showLast() {
        guard !last.isEmpty else { return }
        // It comes next to what is there, also when a new answer is arriving.
        for c in last where !bubbles.contains(where: { $0.kind == .answer && $0.title == c.title && $0.text == c.text && !leaving.contains($0.id) }) {
            var b = Bubble(id: next, kind: .answer)
            (b.title, b.text) = (c.title, c.text)
            bubbles.append(b)
            next += 1
            time[b.id] = Reading.seconds(last.map(\.text).joined(separator: "\n"))
        }
    }

    private mutating func remove(_ which: (Bubble) -> Bool) {
        for b in bubbles where which(b) { time[b.id] = nil; leaving.remove(b.id) }
        bubbles.removeAll(where: which)
    }
}

/// How bubbles look. The user picks it in the settings or by voice.
public struct BubbleStyle: Equatable, Sendable {
    public enum Size: String, CaseIterable, Sendable {
        case small, normal, large, huge
        public var scale: Double { switch self { case .small: 0.88; case .normal: 1; case .large: 1.25; case .huge: 1.55 } }
    }
    public enum Look: String, CaseIterable, Sendable { case automatic, light, dark }
    public var size = Size.normal, look = Look.automatic, showsProgress = true
    public init() {}

    public mutating func apply(_ wish: BubbleWish) {
        let all = Size.allCases, i = all.firstIndex(of: size)!
        switch wish {
        case .bigger: size = all[min(i + 1, all.count - 1)]
        case .smaller: size = all[max(i - 1, 0)]
        case .light: look = .light
        case .dark: look = .dark
        }
    }
}

/// "Make the text bigger", said to Astro about its own bubbles.
public enum BubbleWish: Sendable {
    case bigger, smaller, light, dark

    private static let ends: [(String, BubbleWish)] = [("bigger", .bigger), ("larger", .bigger), ("smaller", .smaller), ("light", .light), ("lighter", .light), ("dark", .dark), ("darker", .dark)]
    /// The second list could also mean text in the app, so it needs a bubble on the screen.
    private static func phrases(showing: Bool) -> [(String, BubbleWish)] {
        let own = ["your text", "your bubbles", "the bubbles", "your words", "your answers", "the bubble text"], shared = ["the text", "the words", "the letters", "the answer", "the cards", "that text"]
        return ends.flatMap { end, wish in
            (own + (showing ? shared : [])).map { ("make \($0) \(end)", wish) } + (showing ? [("\(end) text", wish)] : [])
        }
    }

    public init?(_ text: String, showing: Bool) {
        let t = Shortcuts.tidy(text)
        guard let found = Self.phrases(showing: showing).first(where: { $0.0 == t }) else { return nil }
        self = found.1
    }

    /// The words so far may still become such a wish, so no AI is asked yet.
    public static func mayCome(_ text: String, showing: Bool) -> Bool {
        let t = Shortcuts.tidy(text)
        return !t.isEmpty && phrases(showing: showing).contains { $0.0.hasPrefix(t) }
    }
}
