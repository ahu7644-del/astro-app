import CoreGraphics
import Foundation

/// What Astro draws around the thing a note is about: a ring like one from a pen, and an arrow from the note to it.
/// Everything counts from the top left corner of the main display. `f` is the size of the note's text.
public enum Drawing {
    /// One stroke of a pen that gets thinner. `widths` has one number for each point.
    public struct Stroke: Equatable, Sendable {
        public var points: [CGPoint], widths: [Double]
        public var bounds: CGRect { Drawing.bounds(points) }

        /// The edge of the stroke: along one side, and back along the other.
        public var outline: [CGPoint] {
            func side(_ i: Int, _ sign: Double) -> CGPoint {
                let a = points[max(i - 1, 0)], b = points[min(i + 1, points.count - 1)], l = max(hypot(b.x - a.x, b.y - a.y), 0.001)
                return CGPoint(x: points[i].x - (b.y - a.y) / l * widths[i] / 2 * sign, y: points[i].y + (b.x - a.x) / l * widths[i] / 2 * sign)
            }
            return points.indices.map { side($0, 1) } + points.indices.reversed().map { side($0, -1) }
        }
    }

    public struct Arrow: Equatable, Sendable {
        /// From the note to the tip. The head goes over the tip.
        public var line: [CGPoint], head: [CGPoint]
        public var tip: CGPoint { line[line.count - 1] }
    }

    static func bounds(_ points: [CGPoint]) -> CGRect { points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }

    /// Clockwise from the middle of the left side, thick at first. It never touches the thing itself, unless the display ends there.
    public static func ring(around thing: CGRect, f: Double, in display: CGRect) -> Stroke {
        let box = thing.insetBy(dx: -0.9 * f, dy: -0.65 * f).intersection(display.insetBy(dx: 3, dy: 3))
        guard box.width > 1, box.height > 1 else { return Stroke(points: [], widths: []) }
        let count = 160, a = box.width / 2, b = box.height / 2, drift = min(0.2 * f, 0.1 * a, 0.1 * b)
        // As round as it can be with the thing's corners still inside.
        let x = min(thing.width / 2 / (a - drift), 0.99), y = min(thing.height / 2 / (b - drift), 0.99)
        let n = stride(from: 2.2, through: 12, by: 0.2).first { pow(x, $0) + pow(y, $0) < 0.97 } ?? 12
        var s = Stroke(points: [], widths: [])
        for i in 0...count {
            let t = Double(i) / Double(count), angle = .pi + 2 * .pi * t, c = cos(angle), d = sin(angle)
            // A hand does not end exactly where it began.
            let off = drift * t * t * t
            s.points.append(CGPoint(x: box.midX + (a - off) * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n), y: box.midY + (b - off) * (d < 0 ? -1 : 1) * pow(abs(d), 2 / n)))
            // The pen comes down with its tip.
            s.widths.append((0.08 + 0.11 * exp(-5 * t)) * f * min(0.3 + Double(i) / 4, 1))
        }
        return s
    }

    /// Nil when the note is so close that it needs no arrow.
    public static func arrow(from note: CGRect, to thing: CGRect, f: Double) -> Arrow? {
        let dx = max(thing.minX - note.maxX, note.minX - thing.maxX), dy = max(thing.minY - note.maxY, note.minY - thing.maxY)
        let space = 0.5 * f, sideways = dx >= dy
        guard max(dx, dy) >= 2.2 * f else { return nil }
        func hold(_ v: Double, _ a: Double, _ b: Double) -> Double { a > b ? (a + b) / 2 : min(max(v, a), b) }
        var from: CGPoint, to: CGPoint
        if sideways {
            let right = thing.minX > note.maxX
            // It begins at the note's first line.
            from = CGPoint(x: right ? note.maxX + space : note.minX - space, y: min(note.minY + 1.05 * f, note.maxY))
            to = CGPoint(x: right ? thing.minX - space : thing.maxX + space, y: hold(from.y, thing.midY - thing.height / 4, thing.midY + thing.height / 4))
        } else {
            let down = thing.minY > note.maxY
            from = CGPoint(x: hold(thing.midX, note.minX + f, note.maxX - f), y: down ? note.maxY + space : note.minY - space)
            to = CGPoint(x: hold(from.x, thing.midX - thing.width / 4, thing.midX + thing.width / 4), y: down ? thing.minY - space : thing.maxY + space)
        }
        let w = to.x - from.x, h = to.y - from.y, isSteep = sideways ? abs(h) > abs(w) : abs(w) > abs(h)
        // Straight out of the note and straight into the thing, with the bend between.
        let bend = CGPoint(x: isSteep ? w / 3 : sideways ? 0.45 * w : 0, y: isSteep ? h / 3 : sideways ? 0 : 0.45 * h)
        let b = CGPoint(x: from.x + bend.x, y: from.y + bend.y), c = CGPoint(x: to.x - bend.x, y: to.y - bend.y)
        let line = (0...24).map { i -> CGPoint in
            let t = Double(i) / 24, q = 1 - t
            func at(_ v: KeyPath<CGPoint, CGFloat>) -> Double { q * q * q * from[keyPath: v] + 3 * q * q * t * b[keyPath: v] + 3 * q * t * t * c[keyPath: v] + t * t * t * to[keyPath: v] }
            return CGPoint(x: at(\.x), y: at(\.y))
        }
        let back = atan2(-bend.y, -bend.x)
        func arm(_ side: Double) -> CGPoint { CGPoint(x: to.x + 0.8 * f * cos(back + side), y: to.y + 0.8 * f * sin(back + side)) }
        return Arrow(line: line, head: [arm(0.47), to, arm(-0.47)])
    }

    private static let wishes = ["circle", "point to", "point at", "point out", "where is", "where s", "where are", "where do i", "where can i", "where should i", "where to click", "show me how to", "show me where", "show me which", "which button", "what do i click", "what do i press", "what should i click", "what should i press"]
    /// The user wants to be shown a spot, so what a note is about gets a ring.
    public static func isWanted(_ request: String) -> Bool {
        let words = " " + request.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") + " "
        return wishes.contains { words.contains(" \($0) ") }
    }
}
