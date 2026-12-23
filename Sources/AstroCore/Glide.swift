import CoreGraphics
import Foundation

/// One move of Astro's pointer: a slight curve that speeds up quickly and settles softly.
/// A new move can begin in the middle of another, and takes over its speed.
public struct Glide: Sendable {
    /// How moves feel. The values are in the app's Look.
    public struct Feel: Sendable {
        let shortest: Double, longest: Double, reach: Double, bend: Double, mostBend: Double
        /// Seconds for the shortest and longest moves, the distance of a longest one, and how far a move bows out.
        public init(shortest: Double, longest: Double, reach: Double, bend: Double, mostBend: Double) {
            (self.shortest, self.longest, self.reach, self.bend, self.mostBend) = (shortest, longest, reach, bend, mostBend)
        }
    }

    public let from: CGPoint
    public let to: CGPoint
    public let duration: Double
    private let speed: CGVector
    private let bow: CGVector

    public init(from: CGPoint, to: CGPoint, speed: CGVector = .zero, feel: Feel) {
        (self.from, self.to, self.speed) = (from, to, speed)
        let dx = to.x - from.x, dy = to.y - from.y, distance = hypot(dx, dy)
        duration = feel.shortest + (feel.longest - feel.shortest) * min(1, distance / feel.reach).squareRoot()
        let height = min(distance * feel.bend, feel.mostBend)
        // Moves bow upward, like a hand does.
        let side: Double = dx >= 0 ? 1 : -1
        bow = distance < 1 ? .zero : CGVector(dx: dy / distance * height * side, dy: -dx / distance * height * side)
    }

    /// From rest it jumps off. In the middle of a move it leans into the new one, so nothing jolts.
    private func ease(_ u: Double) -> Double { 1 - pow(1 - pow(u, speed == .zero ? 1.5 : 2), 3) }

    public func position(at time: Double) -> CGPoint {
        let u = min(max(time / duration, 0), 1), s = ease(u), arch = 4 * s * (1 - s)
        // What is left of the earlier speed fades out on the way.
        let rest = duration * u * pow(1 - u, 3)
        return CGPoint(x: from.x + (to.x - from.x) * s + bow.dx * arch + speed.dx * rest, y: from.y + (to.y - from.y) * s + bow.dy * arch + speed.dy * rest)
    }

    /// Points per second.
    public func velocity(at time: Double) -> CGVector {
        guard time < duration else { return .zero }
        let h = 0.000_5, a = position(at: max(time - h, 0)), b = position(at: time + h), d = min(time, h) + h
        return CGVector(dx: (b.x - a.x) / d, dy: (b.y - a.y) / d)
    }
}

/// Something that follows a point softly and never swings past it.
public struct Follow: Sendable {
    public private(set) var place: CGPoint
    private var speed = CGVector.zero
    /// How quickly it follows. About 4 / `pull` seconds after the point stops, it is there.
    private let pull: Double

    public init(at place: CGPoint, pull: Double) { (self.place, self.pull) = (place, pull) }

    /// True while there is still a way to go. The result does not depend on how often it is called.
    public mutating func step(to goal: CGPoint, _ seconds: Double) -> Bool {
        let fade = exp(-pull * seconds)
        func one(_ x: Double, _ v: Double) -> (Double, Double) {
            let k = v + pull * x
            return ((x + k * seconds) * fade, (v - pull * k * seconds) * fade)
        }
        let (x, vx) = one(place.x - goal.x, speed.dx), (y, vy) = one(place.y - goal.y, speed.dy)
        guard hypot(x, y) > 0.1 || hypot(vx, vy) > 2 else {
            (place, speed) = (goal, .zero)
            return false
        }
        (place, speed) = (CGPoint(x: goal.x + x, y: goal.y + y), CGVector(dx: vx, dy: vy))
        return true
    }
}

/// Finds a place for the pointer's label. Here, y counts from the bottom.
public enum Label {
    /// Beside the arrow where there is room: always on the screen, never on the arrow or the target.
    public static func place(size: CGSize, tip: CGPoint, target: CGRect?, inside: CGRect) -> CGPoint {
        let arrow = CGRect(x: tip.x - 4, y: tip.y - 36, width: 48, height: 40)
        // A large target, such as a page, cannot be kept clear.
        let keep = target.flatMap { $0.width < inside.width * 0.6 && $0.height < 160 ? $0.insetBy(dx: -4, dy: -4) : nil } ?? arrow
        let both = keep.union(arrow)
        let spots = [CGPoint(x: tip.x + 14, y: both.minY - size.height - 4), CGPoint(x: tip.x + 14, y: both.maxY + 6),
                     CGPoint(x: tip.x - size.width - 8, y: both.minY - size.height - 4), CGPoint(x: tip.x - size.width - 8, y: both.maxY + 6),
                     CGPoint(x: both.maxX + 6, y: tip.y - size.height / 2), CGPoint(x: both.minX - size.width - 6, y: tip.y - size.height / 2)]
        if let free = spots.first(where: { inside.contains(CGRect(origin: $0, size: size)) }) { return free }
        return CGPoint(x: min(max(spots[0].x, inside.minX), inside.maxX - size.width), y: min(max(spots[0].y, inside.minY), inside.maxY - size.height))
    }
}
