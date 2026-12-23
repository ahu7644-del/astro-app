import CoreGraphics
import Foundation
import ImageIO

/// What a test of a connection found.
public struct ConnectionReport: Equatable, Sendable {
    /// Why it does not work. Nil when it does.
    public var problem: String?
    /// Nil when the test did not get that far.
    public var seesPictures: Bool?
    /// The way Astro uses from now on.
    public var drive = DriveMode.lines
    /// Whether the AI's own computer use works. Nil when it has none that Astro knows, or that could not be tested.
    public var native: Bool?
    /// The user picked this way, and both work.
    public var isChosen = false
    /// Seconds to the first step in each way.
    public var linesSeconds: Double?
    public var nativeSeconds: Double?

    public init(problem: String? = nil) { self.problem = problem }

    public var works: Bool { problem == nil }
    /// In the way that is used.
    public var secondsToFirstStep: Double? { drive == .native ? nativeSeconds : linesSeconds }

    /// Shown before the first test, and for every service nobody tried.
    public static let notTested = "Not tested yet. Press Test to see if it works, if it sees pictures and how fast it is. The test uses a made-up screen, never yours."

    /// The result in plain words, one fact per line.
    public var lines: [String] {
        if let problem { return ["It does not work: " + problem] }
        func time(_ s: Double) -> String { String(format: "%.1f seconds", s) }
        var all = ["It works."]
        switch seesPictures {
        case true?: all.append("It sees pictures of the screen.")
        case false?: all.append("It can’t use pictures, so it works from the list of controls and the text on the screen.")
        case nil: break
        }
        if drive == .native {
            let why = isChosen ? ", as you chose" : ""
            let other = linesSeconds.map { ". Astro’s own way took " + time($0) } ?? ""
            all.append("It uses its own computer use\(why)\(other).")
        } else if native == true {
            let why = isChosen ? "as you chose" : "which was quicker"
            let other = nativeSeconds.map { ". Its own computer use took " + time($0) } ?? ""
            all.append("It uses Astro’s own way, \(why)\(other).")
        } else {
            all.append("It uses Astro’s own way." + (native == false ? " Its own computer use did not work here." : ""))
        }
        if let s = secondsToFirstStep { all.append("First step after " + time(s) + ".") }
        return all
    }
}

/// Tries an AI on a made-up screen. The steps it answers with are only read, never done.
public enum ConnectionTest {
    static let size = CGSize(width: 1000, height: 700)
    /// Where the big green button is, in pixels from the top left.
    static let spot = CGRect(x: 610, y: 430, width: 240, height: 120)
    /// The control to press in the test without a picture.
    static let rightID = 2

    /// Finds out what the AI can do and which way is quicker, and remembers it.
    /// What was known before stays when the test does not get through.
    public static func run(brain: Brain, effort: Effort = .fast) async -> ConnectionReport {
        guard let image = picture() else { return ConnectionReport(problem: "Astro could not draw the test screen.") }
        let system = await MainActor.run { Agent.instructions }
        let see = question(system, image, effort), read = question(system, nil, effort)
        guard let http = brain as? HTTPBrain else { return await lines(brain, see, read, sight: { nil }) }

        // Everything is tried with an empty memory, and only a good result is kept.
        let bench = CapabilityStore(nil), trial = http.with(bench)
        do {
            // Both open the connection, so the first question is not slowed down by it.
            if trial.isOwnAddress { try await trial.discover() } else { trial.remember(trial.fresh); _ = try? await trial.models() }
        } catch { return ConnectionReport(problem: error.localizedDescription) }

        var report = await lines(trial, see, read, sight: { trial.known.pictures })
        guard report.works else { return report }
        var best = trial.known
        best.pictures = report.seesPictures
        best.linesSeconds = report.linesSeconds
        best.drive = .lines

        // An AI may miss with JSON lines and hit with the tool it was trained on.
        if trial.known.pictures != false, let format = trial.nativeFormat(best) {
            var can = best
            if format != can.format { (can.format, can.thinking, can.streams) = (format, .effort, true) }
            (can.pictures, can.native, can.drive) = (nil, nil, .native)
            trial.remember(can)
            let t = await attempt(trial, see, clicksSpot) { trial.known.drive == .native }
            let after = trial.known
            if t.isRight, after.drive == .native {
                (report.native, report.nativeSeconds) = (true, t.seconds)
                // Without a hit in lines, only this way can use the picture.
                if report.seesPictures != true || (t.seconds ?? .infinity) < (report.linesSeconds ?? .infinity) {
                    report.drive = .native
                    let known = best
                    best = after
                    best.linesSeconds = known.linesSeconds
                }
                report.seesPictures = true
                best.pictures = true
            } else if !(t.problem.map { BrainError.passes($0) } ?? false) { report.native = false }
            best.native = report.native
            best.nativeSeconds = report.nativeSeconds
        }
        best.best = report.drive
        // A test that was called off learned nothing from its last questions.
        guard !Task.isCancelled else { return report }
        http.remember(best)
        return report
    }

    // MARK: - One way

    /// Tries JSON lines, with the picture first. `sight` tells whether the service took the picture.
    private static func lines(_ brain: Brain, _ see: BrainRequest, _ read: BrainRequest, sight: () -> Bool?) async -> ConnectionReport {
        var report = ConnectionReport()
        for _ in 0..<2 {
            let t = await attempt(brain, see, clicksSpot) { sight() != false }
            if let e = t.problem { return ConnectionReport(problem: e.localizedDescription) }
            if sight() == false { break }
            if t.isRight {
                (report.seesPictures, report.linesSeconds) = (true, t.seconds)
                return report
            }
        }
        // It missed twice, or it got no picture. Whether it can work without one is another question.
        report.seesPictures = false
        for _ in 0..<2 {
            let t = await attempt(brain, read, pressesRight) { true }
            if let e = t.problem { return ConnectionReport(problem: e.localizedDescription) }
            if t.isRight {
                report.linesSeconds = t.seconds
                return report
            }
        }
        return ConnectionReport(problem: "The AI answered, but not with a step Astro can use. Try another model.")
    }

    private struct Try {
        var isRight = false
        var seconds: Double?
        var problem: Error?
    }

    /// Asks once, and once more for a fair time when the first question found out something, such as a refused setting.
    private static func attempt(_ brain: Brain, _ q: BrainRequest, _ right: @Sendable (Action) -> Bool, stillFits: () -> Bool) async -> Try {
        let http = brain as? HTTPBrain
        let before = http?.known
        let first = await once(brain, q, right)
        guard first.isRight, http?.known != before, stillFits() else { return first }
        let second = await once(brain, q, right)
        return second.isRight ? second : first
    }

    private static func once(_ brain: Brain, _ q: BrainRequest, _ right: @Sendable (Action) -> Bool) async -> Try {
        let start = ContinuousClock.now
        var stream = ObjectStream(), t = Try()
        do {
            for try await piece in PatientBrain(brain, seconds: 120).answer(q) {
                for json in stream.add(piece) {
                    guard let command = try? CommandParser.parse(json) else { return t }
                    switch command {
                    // These may come before the step.
                    case .say, .note, .plan, .act(.wait, _): continue
                    case .listen, .done, .giveUp: return t
                    case .act(let action, _):
                        t.seconds = (ContinuousClock.now - start) / .seconds(1)
                        t.isRight = right(action)
                        return t
                    }
                }
            }
        } catch { t.problem = error }
        return t
    }

    @Sendable private static func clicksSpot(_ a: Action) -> Bool {
        guard case .clickPoint(let x, let y, _) = a else { return false }
        return spot.contains(CGPoint(x: x, y: y))
    }
    @Sendable private static func pressesRight(_ a: Action) -> Bool { a == .press(rightID) }

    // MARK: - The made-up screen

    /// The same kind of question as in real work. With a picture nothing is listed, so only the picture helps.
    static func question(_ system: String, _ image: Data?, _ effort: Effort) -> BrainRequest {
        var scene = Scene(app: "Practice", window: "Practice")
        let ask: String
        if let image {
            scene.image = image
            scene.imageSize = size
            scene.screen = CGRect(origin: .zero, size: size)
            ask = "Click the middle of the large green button once."
        } else {
            scene.elements = [Element(id: 1, role: "button", label: "Red"), Element(id: rightID, role: "button", label: "Green"), Element(id: 3, role: "button", label: "Blue")]
            ask = "Press the button called Green once."
        }
        var q = BrainRequest(system: system, turns: [Turn(.user, "The user asked: \(ask)\n\nScreen now:\n\(scene.summary)")], image: image)
        q.effort = effort
        return q
    }

    /// A window with plain grey buttons and one large green one, as a JPEG. It holds nothing real.
    static func picture() -> Data? {
        guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        func fill(_ r: CGRect, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
            c.setFillColor(red: red, green: green, blue: blue, alpha: 1)
            // Drawing counts from the bottom.
            c.fill(CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height))
        }
        fill(CGRect(origin: .zero, size: size), 0.55, 0.65, 0.8)
        fill(CGRect(x: 80, y: 60, width: 840, height: 580), 0.97, 0.97, 0.97)
        fill(CGRect(x: 80, y: 60, width: 840, height: 40), 0.86, 0.86, 0.88)
        for (x, y) in [(130.0, 150.0), (330.0, 150.0), (130.0, 260.0), (330.0, 260.0), (130.0, 480.0)] {
            fill(CGRect(x: x, y: y, width: 150, height: 50), 0.8, 0.8, 0.82)
        }
        fill(spot, 0.1, 0.65, 0.25)
        guard let image = c.makeImage() else { return nil }
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }
}
