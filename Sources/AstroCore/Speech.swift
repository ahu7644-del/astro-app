import Foundation

/// Plain rules for words that arrive while the user is still talking.
/// They are English. In other languages Astro waits for a pause or for more words.
public enum Speech {
    /// Split the same way everywhere, or numbers would shift the count and hide a correction.
    public static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    private static let nos: Set<String> = Set("""
        no not don't dont doesn't didn't isn't shouldn't won't never nah nevermind abort skip undo stop wait cancel nothing nope nein nicht kein keine nie niemals warte halt non pas jamais arrête arrete arrêtez attends attendez
        nunca para espera cancela não pare nao mai aspetta fermati basta niet nee nooit wacht inte nej aldrig vänta ikke aldri vent ei älä nie nic czekaj ne nikdy čekej počkej не нет ні стоп όχι μην hayır yapma dur bekle không đừng jangan tidak لا لیکن नहीं मत לא nu
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    /// A word that may take a step back, in any place. Too many is fine: auto mode then waits for a click.
    public static func saysNo(_ text: String) -> Bool {
        words(text).contains(where: nos.contains) || ["hold on", "hang on", "hold it", "leave it", "forget it", "never mind", "hör auf"].contains { text.lowercased().contains($0) }
            // These are written without spaces between the words.
            || ["不", "别", "別", "没", "停", "いいえ", "ない", "やめ", "待っ", "いや", "그만", "아니", "마세요", "하지 마", "멈춰", "잠깐", "ไม่", "อย่า", "หยุด"].contains(where: text.contains)
    }

    private static let open: Set<String> = ["and", "then", "to", "the", "a", "an", "or", "but", "with", "for", "in", "on", "of", "my", "that", "from", "into", "called", "at", "by", "if", "when", "because", "so"]
    /// The sentence may well go on, so it is not worth asking the AI yet.
    static func isUnfinished(_ text: String) -> Bool { words(text).last.map(open.contains) ?? false }
    /// Nobody ends a sentence here, so a longer silence is fine. "Turn the lights on" does end.
    public static func expectsMore(_ text: String) -> Bool { ["and", "then", "to", "the", "a", "an", "or", "but"].contains(words(text).last ?? "") }

    /// Hardly anybody ends here either, but some sentences do: "what are you looking for".
    private static let hanging: Set<String> = ["with", "for", "of", "my", "from", "into", "called", "named", "at", "by", "if", "when", "because", "about", "between", "until", "than", "um", "uh", "uhm", "er",
                                               "your", "his", "her", "their", "our", "some", "every", "very", "more", "next", "another"]
    private static let empty: Set<String> = open.union(["um", "uh", "uhm", "er", "hmm", "like", "well", "okay", "ok", "please", "just", "also", "i", "you", "it", "is", "are", "was", "be", "yeah", "right", "this"])
    private static let verbs: Set<String> = [
        "open", "go", "write", "type", "search", "find", "look", "play", "pause", "click", "press", "scroll", "send", "reply", "delete", "make", "create", "add", "close",
        "show", "put", "copy", "paste", "move", "turn", "set", "start", "save", "read", "tell", "call", "switch", "select", "change", "remove", "book", "buy", "share", "print",
    ]
    /// Whether the new words give Astro something to act on: a step with its target, a good piece of text, or a pause.
    static func adds(_ text: String, to told: String, paused: Bool) -> Bool {
        let all = words(text), old = words(told)
        // Words that were heard differently before count as new.
        let same = zip(all, old).prefix { $0 == $1 }.count
        let new = Array(all.dropFirst(same))
        guard new.contains(where: { !empty.contains($0) }) else { return false }
        if paused { return true }
        if isUnfinished(text) { return false }
        if let v = new.firstIndex(where: verbs.contains), new.dropFirst(v + 1).contains(where: { !empty.contains($0) }) { return true }
        return new.count >= 8
    }

    /// Milliseconds of silence, counted from the first short pause: until the AI hears that the user is done,
    /// and until the sentence is over. In between, new words still belong to the same sentence.
    public static func silence(after text: String) -> (tell: Int, end: Int) {
        // After "and" or "to" there is more to come.
        if expectsMore(text) { return (3000, 3000) }
        // Thinking of a name or a number takes a moment.
        if hanging.contains(words(text).last ?? "") { return (1600, 1600) }
        return (isComplete(text) ? 350 : 850, 850)
    }

    private static let requests: Set<String> = [
        "what", "what's", "how", "how's", "where", "where's", "who", "who's", "why", "which", "when",
        "ask", "remind", "summarize", "explain", "translate", "check", "schedule", "message", "email", "text", "give", "clean", "zoom", "fix",
    ]
    /// Dictated text can always go on. And the log writes a sentence down when it is told that it is over,
    /// but "type hunter2" does not show yet that "in the password field" is coming.
    private static let dictating: Set<String> = ["type", "enter", "put", "use", "write", "pass", "password", "passcode", "pin", "code", "key"]
    /// Nobody can tell yet what the word after these will be.
    private static let dangling: Set<String> = [
        "about", "near", "under", "over", "between", "after", "before", "until", "than", "as", "off", "up", "down", "out", "through", "without", "during", "around", "where", "what", "which", "who", "how", "why",
        "your", "his", "her", "their", "our", "its", "some", "any", "every", "all", "both", "each", "more", "very", "too", "new", "next", "last", "first", "other", "another",
        "were", "do", "does", "did", "can", "could", "will", "would", "should", "must", "have", "has", "had", "want", "wants", "need", "needs", "i'm", "i'll", "it's", "let's", "ask", "remind",
        // The next word may correct what came before.
        "no", "not", "don't", "wait", "sorry", "actually", "mean", "meant", "scratch", "maybe",
        // Numbers and spoken addresses go on: "twenty" may become "twenty five minutes".
        "zero", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "million", "half", "quarter", "double", "plus", "minus", "number",
        "point", "dot", "slash", "dash", "colon", "underscore",
    ]
    /// These end a sentence, though they give Astro nothing to act on.
    private static let closing: Set<String> = ["it", "you", "right"]
    /// Someone or something still has to follow: "tell Sam" what?
    private static let giving: Set<String> = ["tell", "ask", "remind", "give", "show", "send", "message", "text", "email", "let"]
    /// The sentence is clearly over. When in doubt it is not, also in every language but English, because waiting only costs half a second.
    static func isComplete(_ text: String) -> Bool {
        if let sign = text.trimmingCharacters(in: .whitespacesAndNewlines).last, ",:;-–…".contains(sign) { return false }
        var w = words(text)
        while w.last == "please" { w.removeLast() }
        guard w.count > 1, let last = w.last, w.contains(where: { verbs.contains($0) || requests.contains($0) }), !w.contains(where: dictating.contains) else { return false }
        let previous = w[w.count - 2]
        if dangling.contains(last) || verbs.contains(last) || (empty.contains(last) && !closing.contains(last)) { return false }
        if giving.contains(previous) || last.contains(where: { $0.isNumber }) { return false }
        // "Click the second one", but "a timer for one".
        return last != "one" || ["the", "this", "that", "first", "second", "third", "next", "last", "other", "new"].contains(previous)
    }

    /// After these the word is what the user wants to press or write: "press cancel", "type no in the box".
    private static let naming: Set<String> = ["click", "press", "choose", "pick", "select", "type", "write", "reply", "say", "says", "said", "answer", "answers", "tap", "hit", "put", "the", "a", "an", "called", "named", "word"]
    /// Before and after these, the word belongs to a normal sentence.
    private static let before: [String: Set<String>] = [
        "no": ["is", "are", "was", "were", "be", "been", "there's", "it's", "has", "have", "had", "i've", "we've", "with", "or", "to", "by", "means", "of", "in", "got", "there",
               "need", "needs", "see", "sees", "know", "make", "makes", "made", "yes", "maybe", "absolutely", "take", "takes", "get", "find", "want", "wants", "give", "gives", "leaves", "leave", "at", "under", "that"],
        "wait": ["to", "can't", "cannot", "must", "should", "will", "can", "could", "would", "i'll", "we'll", "don't", "not", "please", "long", "and", "then", "they", "we", "i", "you", "just"],
        "stop": ["to", "can't", "don't", "bus", "non", "full", "train", "next", "not", "must", "should", "will", "and", "then", "that", "last", "first"],
        "sorry": ["i'm", "am", "so", "feel", "feels", "very", "are", "is", "be", "we're", "really", "he's", "she's", "they're", "was", "i", "terribly"],
        "actually": ["is", "are", "was", "were", "it's", "that's", "i", "we", "he", "she", "they", "you", "not", "did", "does", "do", "can", "has", "have", "that", "who", "what", "i'm", "will", "would", "it", "this", "what's", "if"],
        "cancel": ["to", "i", "you", "can", "please", "and", "then", "don't", "not", "should", "will"],
    ]
    private static let after: [String: Set<String>] = [
        "no": ["one", "longer", "more", "problem", "matter", "idea", "need", "way", "doubt", "reply", "answer", "entry", "thanks", "smoking", "parking", "reason", "worries", "time", "rush", "hurry", "pressure", "big", "charge", "cost"],
        "wait": ["for", "until", "till", "time", "times", "list", "staff", "here", "there", "outside", "at", "in"],
        "sorry": ["for", "to", "about", "that", "i'm", "we", "but", "we're", "note", "card"],
        "stop": ["the", "a", "my", "sign", "by", "at", "watch", "motion", "for", "playing", "music", "recording", "timer", "in", "on", "all"],
        "instead": ["of"], "mean": ["business", "is", "it", "that", "to"], "meant": ["is", "it", "to"],
    ]
    /// A new order right after the word makes it a correction all the same: "call her, no, call Sam".
    private static let restarts: [String: Set<String>] = [
        "no": verbs.union(["to", "here", "the", "make", "use", "not", "wait", "i", "actually", "don't", "keep"]), "wait": verbs, "actually": verbs, "sorry": verbs,
    ]
    /// Unless these come first: "I can't wait to see you", "don't wait, call me".
    private static let never: Set<String> = ["to", "can't", "cannot", "don't", "not", "will", "should", "must", "is", "are", "was", "there's", "has", "have", "had", "of"]

    /// Whether the words after the first `count` hold a real correction. A signal word that comes last could still
    /// go either way, so it is left open until the next word or a pause: then `rest` says from where to look again.
    static func corrects(_ text: String, after count: Int, settled: Bool) -> (yes: Bool, rest: Int) {
        let w = words(text)
        guard count < w.count else { return (false, w.count) }
        for i in count..<w.count {
            let word = w[i], last = i > 0 ? w[i - 1] : "", next = i + 1 < w.count ? w[i + 1] : nil
            guard ["no", "wait", "stop", "sorry", "actually", "instead", "scratch", "cancel", "mean", "meant"].contains(word) else { continue }
            if naming.contains(last), word != "actually" { continue }
            guard let next = next ?? (settled ? "" : nil) else { return (false, i) }
            switch word {
            case "scratch": if ["that", "it"].contains(next) { return (true, i + 1) }
            case "cancel":
                if before[word]?.contains(last) == true { continue }
                if ["", "it", "everything"].contains(next) || w.dropFirst(i + 1).starts(with: ["the", "whole", "thing"]) { return (true, i + 1) }
                // "Cancel that", but not "cancel that appointment".
                if ["that", "this"].contains(next), i + 2 == w.count { return settled ? (true, i + 1) : (false, i) }
            case "mean", "meant": if last == "i", i == 1 || !["what", "that", "how"].contains(w[i - 2]), !next.isEmpty, after[word]?.contains(next) != true { return (true, i + 1) }
            default:
                // "Tell her no, I can't come"
                if i > 1, ["tell", "ask", "told"].contains(w[i - 2]), !verbs.contains(next) { continue }
                if word == "no", i > 1, last == "and" || last == "or", w[i - 2] == "yes" { continue }
                if restarts[word]?.contains(next) == true, !never.contains(last) { return (true, i + 1) }
                if before[word]?.contains(last) != true, after[word]?.contains(next) != true { return (true, i + 1) }
            }
        }
        return (false, w.count)
    }
}

/// Keeps every word of one utterance. After a pause, the recognition on this Mac may start its text over,
/// and what was said before the pause would be gone.
public struct Transcript: Sendable {
    private var kept = "", part = ""
    /// Recognition closed this part. What comes next may leave it out.
    private var isOver = false

    public init() {}

    public var text: String { [kept, part].filter { !$0.isEmpty }.joined(separator: " ") }

    /// `closes`: recognition is done with this part. `last`: nothing comes after this.
    public mutating func add(_ words: String, closes: Bool = false, last: Bool = false) {
        let new = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { isOver = isOver || closes; return }
        if !kept.isEmpty || isOver, Self.goesOn(new, from: text) {
            // It gave everything once more.
            (kept, part) = ("", new)
        } else if last, isOver, Self.goesOn(new, from: part) {
            part = new
        } else if isOver || Self.startsOver(new, after: part) {
            (kept, part) = (text, new)
        } else { part = new }
        isOver = closes
    }

    /// Most words are the same at the same places, so it is the old text and maybe more.
    private static func goesOn(_ new: String, from old: String) -> Bool {
        let a = Speech.words(old), b = Speech.words(new)
        guard !a.isEmpty, b.count >= a.count else { return false }
        return zip(a, b).filter { $0 == $1 }.count * 10 >= a.count * 7
    }

    /// Not every macOS says when it closes a part. Then a much shorter text with another beginning gives it away.
    private static func startsOver(_ new: String, after old: String) -> Bool {
        let a = Speech.words(old), b = Speech.words(new)
        return a.count >= 4 && b.count * 2 <= a.count && a.first != b.first && !a.starts(with: b)
    }
}

/// Words that speech recognition should expect. It takes about a hundred, so the likely ones come first.
public enum Vocabulary {
    public static let most = 100
    private static let usual = ["Astro", "Safari", "Chrome", "Gmail", "YouTube", "Google", "ChatGPT", "Wikipedia", "GitHub", "new tab", "scroll down", "click", "sign in"]

    /// `open`: apps that run, `screen`: names in the front window, `apps`: everything installed.
    public static func pick(open: [String], screen: [String], apps: [String]) -> [String] {
        var out: [String] = [], had = Set<String>()
        func add(_ list: [String], _ room: Int) {
            var left = room
            for w in list where left > 0 && out.count < most {
                let w = w.trimmingCharacters(in: .whitespacesAndNewlines)
                guard w.count > 1, w.count <= 40, w.split(separator: " ").count <= 4, w.contains(where: \.isLetter), !w.contains("://"), had.insert(w.lowercased()).inserted else { continue }
                out.append(w)
                left -= 1
            }
        }
        add(usual, usual.count)
        add(open, 20)
        add(screen, 35)
        add(apps, most)
        return out
    }
}
