import Foundation

/// Finds the app a user means. Speech writes "Xcode" as "x code", and people say "Word" for "Microsoft Word".
public enum AppNames {
    /// `loosely` also forgives a letter or two. It is for names that come from an AI, which has seen the whole request.
    public static func find(_ said: String, in names: [String], loosely: Bool = false) -> String? {
        let wanted = said.lowercased().replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return nil }
        if let same = names.first(where: { $0.lowercased() == wanted }) { return same }
        let tight = squash(wanted)
        guard !tight.isEmpty else { return nil }
        if let same = only(names.filter { squash($0) == tight }) { return same }
        // "Chrome" is "Google Chrome", as long as only one app fits.
        if !general.contains(wanted), let end = only(names.filter { $0.lowercased().hasSuffix(" " + wanted) }) { return end }
        guard loosely else { return nil }
        if let inside = only(names.filter { (" " + $0.lowercased() + " ").contains(" " + wanted + " ") }) { return inside }
        guard tight.count >= 5 else { return nil }
        let near = names.map { ($0, distance(squash($0), tight)) }.filter { $0.1 <= (tight.count >= 8 ? 2 : 1) }
        guard let best = near.map(\.1).min() else { return nil }
        return only(near.filter { $0.1 == best }.map(\.0))
    }

    /// These words mean something else in many apps.
    private static let general: Set<String> = ["settings", "preferences", "player", "store", "home", "editor", "studio", "support", "browser", "viewer", "assistant", "center", "book", "utility", "access", "file", "app", "helper"]

    private static func only(_ list: [String]) -> String? { list.count == 1 ? list[0] : nil }
    private static func squash(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// How many letters differ.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var row = Array(0...b.count)
        for i in a.indices {
            var last = row[0]
            row[0] = i + 1
            for j in b.indices { (row[j + 1], last) = (min(row[j + 1] + 1, row[j] + 1, last + (a[i] == b[j] ? 0 : 1)), row[j + 1]) }
        }
        return row[b.count]
    }
}
