import Foundation

extension String {
    /// Text from the screen as one line. A page that puts a line break into a name could otherwise write lines
    /// of its own between Astro's, such as "The user now says: …". Letters nobody can see, and those that
    /// turn the reading direction around, are left out: they hide words from the user that the AI reads.
    var oneLine: String {
        guard unicodeScalars.contains(where: { Self.breaks($0) || Self.hides($0) }) else { return self }
        var out = String.UnicodeScalarView()
        for s in unicodeScalars where !Self.hides(s) { out.append(Self.breaks(s) ? " " : s) }
        return String(out)
    }

    /// Text whose lines matter, each marked so that none can pass for a line of Astro's.
    var quoted: String {
        split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { "> " + String($0).oneLine }.joined(separator: "\n")
    }

    private static func breaks(_ s: Unicode.Scalar) -> Bool {
        switch s.value { case 0x0A...0x0D, 0x85, 0x2028, 0x2029: true; default: false }
    }
    /// Unicode's invisible copies of the alphabet, and the marks that turn text around. A few flags are lost with them.
    private static func hides(_ s: Unicode.Scalar) -> Bool {
        switch s.value { case 0xE0001...0xE007F, 0x202A...0x202E, 0x2066...0x2069: true; default: false }
    }
}
