import CoreGraphics
import Foundation

/// Lets words appear at a calm, even speed, however unevenly the AI sends them.
public struct Typist: Equatable, Sendable {
    /// Letters a second. People read about 20, so the text stays a little ahead of the eye.
    public static let calm = 38.0, quickest = 80.0
    /// So many of the newest letters are still fading in.
    public static let fade = 9.0

    public private(set) var letters: [Character] = []
    /// How far it is, in letters. The last ones need `fade` more to be fully there.
    public private(set) var shown = 0.0
    /// It begins at its usual speed, because the card is waiting for the first word.
    private var speed = Typist.calm
    private var isWhole = false

    public init() {}

    /// The newest text. What is on the screen stays, as long as the new text begins the same way.
    public mutating func aim(_ text: String, whole: Bool) {
        let new = Array(text)
        if new != letters {
            let same = zip(new, letters).prefix { $0 == $1 }.count
            if same < letters.count { shown = min(shown, Double(same)) }
            letters = new
        }
        isWhole = whole
    }

    private var end: Double { Double(letters.count) + (isWhole ? Self.fade : 0) }
    /// Letters that have not begun to appear.
    public var rest: Int { max(0, letters.count - Int(shown)) }
    /// Everything is there, and nothing more is coming.
    public var isDone: Bool { isWhole && shown >= end }
    /// Nothing would change with time.
    public var isStill: Bool { shown >= end }

    public mutating func tick(_ seconds: Double) {
        guard !isStill else { speed = min(speed, Self.calm / 2); return }
        // A long text goes faster, and it slows down gently when the AI does not keep up.
        var want = min(Self.quickest, Self.calm + max(0, Double(rest) - 80) * 0.15)
        if !isWhole { want *= min(1, max(0.25, Double(rest) / 14)) }
        speed += (want - speed) * min(1, seconds * 6)
        shown = min(end, shown + speed * seconds)
    }

    /// Everything at once, for Reduce Motion.
    public mutating func jump() { shown = end }

    /// How strong a letter is, from 0 to 1.
    public func strength(_ i: Int) -> Double { min(1, max(0, (shown - Double(i)) / Self.fade)) }
    /// The letters that are fully there, and those that are fading in.
    public var parts: (solid: Int, fading: Range<Int>) {
        let solid = min(letters.count, max(0, Int(shown - Self.fade) + (shown >= Self.fade ? 1 : 0)))
        return (solid, solid..<max(solid, min(letters.count, Int(shown.rounded(.up)))))
    }
}

/// How a bubble comes out of the bar or out of the bubble before it, like a dividing cell:
/// a bud swells out, the neck gets thin and breaks, and the new cell grows into its place.
/// All rectangles count from the top left corner. Every moment has the same kind of shapes, so macOS can play it by itself.
public struct CellSplit: Equatable, Sendable {
    public struct Shape: Equatable, Sendable {
        public var cell: CGRect, radius: Double
        /// The two halves of the neck, each from its wide end to its tip. They meet in the middle until it breaks.
        public var nub: Horn, tail: Horn
    }
    /// A soft horn that gets thin toward its tip. `a` and `b` are its corners, `bendA` and `bendB` pull its sides inward.
    public struct Horn: Equatable, Sendable {
        public var a: CGPoint, bendA: CGPoint, tipA: CGPoint, bendTipA: CGPoint
        public var b: CGPoint, bendB: CGPoint, tipB: CGPoint, bendTipB: CGPoint

        public var width: Double { hypot(tipA.x - tipB.x, tipA.y - tipB.y) }
        public var path: CGPath {
            let p = CGMutablePath()
            p.move(to: a)
            p.addCurve(to: tipA, control1: bendA, control2: bendTipA)
            p.addLine(to: tipB)
            p.addCurve(to: b, control1: bendTipB, control2: bendB)
            p.closeSubpath()
            return p
        }
    }

    public static let breaks = 0.42, radius = 18.0
    /// How long the neck gets, and how far around the cell it holds on, in radians.
    private static let stretch = 24.0, hold = 1.2
    public let mother: CGRect, daughter: CGRect
    /// The bar is glass with round ends, so the drop keeps away from them.
    public let fromBar: Bool

    public init(mother: CGRect, daughter: CGRect, fromBar: Bool) { (self.mother, self.daughter, self.fromBar) = (mother, daughter, fromBar) }

    private static func smooth(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
    /// A spring: it sets off gently, moves fast, and comes to rest with the smallest swing.
    private static func soft(_ x: Double) -> Double {
        let x = min(1, max(0, x))
        func spring(_ x: Double) -> Double { 1 - exp(-8 * x) * (cos(5 * x) + 8 / 5 * sin(5 * x)) }
        return spring(x) + (1 - spring(1)) * x * x * x
    }
    private static func mix(_ a: Double, _ b: Double, _ x: Double) -> Double { a + (b - a) * x }

    private var bud: Double { min(48, daughter.height, daughter.width, max(30, mother.height)) }

    /// Where the bud begins, inside the mother, its direction, where it leaves the mother, and where it is when the neck breaks.
    private var way: (from: CGPoint, u: CGVector, edge: CGPoint, to: CGPoint) {
        let side = bud / 2, m = mother.insetBy(dx: min(fromBar ? mother.height / 2 + bud : side + 6, mother.width / 2), dy: min(side, mother.height / 2))
        let aim = CGPoint(x: daughter.midX, y: daughter.midY)
        var from = CGPoint(x: min(max(aim.x, m.minX), m.maxX), y: min(max(aim.y, m.minY), m.maxY))
        if fromBar { from.y = mother.maxY - side }
        // Straight out of the nearest side, so that the neck stands upright on it. Then it flies to its place.
        let dx = aim.x - from.x, dy = aim.y - from.y, isUpright = fromBar || abs(dx) <= abs(dy)
        let u = isUpright ? CGVector(dx: 0, dy: fromBar || dy >= 0 ? 1 : -1) : CGVector(dx: dx > 0 ? 1 : -1, dy: 0)
        let out = isUpright ? (u.dy > 0 ? mother.maxY - from.y : from.y - mother.minY) : (u.dx > 0 ? mother.maxX - from.x : from.x - mother.minX)
        func at(_ d: Double) -> CGPoint { CGPoint(x: from.x + u.dx * d, y: from.y + u.dy * d) }
        return (from, u, at(out - 1), at(out + side + Self.stretch))
    }

    /// The shapes at a moment between 0 and 1.
    public func at(_ time: Double) -> Shape {
        let t = min(1, max(0, time)), (from, u, edge, to) = way, n = CGVector(dx: -u.dy, dy: u.dx)
        let out = Self.smooth(t / Self.breaks), grow = (t - Self.breaks) / (1 - Self.breaks)
        func move(_ p: CGPoint, _ along: Double, _ across: Double) -> CGPoint { CGPoint(x: p.x + u.dx * along + n.dx * across, y: p.y + u.dy * along + n.dy * across) }

        // The cell itself.
        var cell: CGRect, round: Double
        if grow <= 0 {
            let size = Self.mix(bud * 0.6, bud, out), c = CGPoint(x: Self.mix(from.x, to.x, out), y: Self.mix(from.y, to.y, out))
            (cell, round) = (CGRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size), size / 2)
        } else {
            let e = Self.soft(grow), w = Self.mix(bud, daughter.width, e), h = Self.mix(bud, daughter.height, e)
            let mid = CGPoint(x: Self.mix(to.x, daughter.midX, e), y: Self.mix(to.y, daughter.midY, e))
            cell = grow >= 1 ? daughter : CGRect(x: mid.x - w / 2, y: mid.y - h / 2, width: w, height: h)
            round = min(Self.mix(bud / 2, Self.radius, min(1, e)), min(cell.width, cell.height) / 2)
        }

        // The round part of the cell that the neck hangs on, at the side of the mother.
        let r = min(bud, cell.width, cell.height) / 2
        let reach = (u.dx == 0 ? cell.height : cell.width) / 2
        let hook = move(CGPoint(x: cell.midX, y: cell.midY), min(0, r - reach), 0)
        let angle = Self.hold, gap = max(0, (hook.x - edge.x) * u.dx + (hook.y - edge.y) * u.dy - r * cos(angle))

        // After the neck broke, both ends are pulled back.
        let left = 1 - Self.smooth(max(0, grow) / 0.32), half = grow <= 0 ? r * 0.85 * (1 - out * out * out) : 0
        let long = grow <= 0 ? gap / 2 : (bud / 2 * (1 - cos(angle)) + Self.stretch + 1) / 2 * left
        let foot = r * Self.mix(1.9, 1.35, out) * (grow <= 0 ? 1 : left)
        func horn(_ root: CGPoint, _ wide: Double, _ lean: (along: Double, across: Double), _ tip: CGPoint, _ toward: Double) -> Horn {
            let pull = abs((tip.x - root.x) * u.dx + (tip.y - root.y) * u.dy) * 0.5
            return Horn(a: move(root, 0, wide), bendA: move(root, lean.along, wide + lean.across), tipA: move(tip, 0, half), bendTipA: move(tip, toward * pull, half),
                        b: move(root, 0, -wide), bendB: move(root, lean.along, -wide - lean.across), tipB: move(tip, 0, -half), bendTipB: move(tip, toward * pull, -half))
        }
        let nub = horn(edge, foot, (0, (half - foot) * 0.6), move(edge, long, 0), -1)
        // It leaves the cell along its round side.
        let slide = min(r * 0.5, long * 0.6)
        let tail = horn(move(hook, -r * cos(angle), 0), r * sin(angle), (-slide * sin(angle), -slide * cos(angle)), move(hook, -r * cos(angle) - long, 0), 1)
        return Shape(cell: cell, radius: round, nub: nub, tail: tail)
    }

    /// The way of a cell whose place changes while it divides, because more words came. It turns to each new place without a jump.
    public struct Course: Sendable {
        private var legs: [(split: CellSplit, from: Double)]
        public init(_ split: CellSplit) { legs = [(split, 0)] }
        /// `time` is now, from 0 to 1.
        public mutating func turn(to daughter: CGRect, at time: Double) {
            let s = legs[0].split
            legs.append((CellSplit(mother: s.mother, daughter: daughter, fromBar: s.fromBar), min(time, 0.99)))
        }
        public func at(_ time: Double) -> Shape {
            legs.dropFirst().reduce(legs[0].split.at(time)) { $0.mixed(with: $1.split.at(time), smooth((time - $1.from) / (1 - $1.from))) }
        }
    }

    /// The part of the screen it needs, with room for the shadow.
    public var area: CGRect {
        let to = way.to
        return mother.union(daughter).union(CGRect(x: to.x - bud, y: to.y - bud, width: bud * 2, height: bud * 2)).insetBy(dx: -40, dy: -40).integral
    }
}

private extension CellSplit.Shape {
    func mixed(with o: Self, _ x: Double) -> Self {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * x }
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: mix(a.x, b.x), y: mix(a.y, b.y)) }
        func mix(_ a: CellSplit.Horn, _ b: CellSplit.Horn) -> CellSplit.Horn {
            .init(a: mix(a.a, b.a), bendA: mix(a.bendA, b.bendA), tipA: mix(a.tipA, b.tipA), bendTipA: mix(a.bendTipA, b.bendTipA),
                  b: mix(a.b, b.b), bendB: mix(a.bendB, b.bendB), tipB: mix(a.tipB, b.tipB), bendTipB: mix(a.bendTipB, b.bendTipB))
        }
        let c = CGRect(x: mix(cell.minX, o.cell.minX), y: mix(cell.minY, o.cell.minY), width: mix(cell.width, o.cell.width), height: mix(cell.height, o.cell.height))
        return .init(cell: c, radius: mix(radius, o.radius), nub: mix(nub, o.nub), tail: mix(tail, o.tail))
    }
}
