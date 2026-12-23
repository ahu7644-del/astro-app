import Foundation

/// How the user wants an AI with computer use of its own to work.
public enum DriveChoice: String, CaseIterable, Sendable {
    case automatic, native, lines

    public var name: String {
        switch self {
        case .automatic: return "Automatic (the quicker one in the test)"
        case .native: return "Its own computer use"
        case .lines: return "Astro’s way"
        }
    }

    /// The way that is really used. A way that is not known to work is never forced.
    func drive(_ can: Capabilities) -> DriveMode {
        guard can.native == true else { return .lines }
        switch self {
        case .automatic: return can.best ?? can.drive ?? .lines
        case .native: return .native
        case .lines: return .lines
        }
    }

    /// Why the AI may work in another way than the one picked. Nil when there is nothing to explain.
    public func note(_ can: Capabilities, sendsPictures: Bool) -> String? {
        if self == .native, can.native == nil { return "Astro uses its own way until a test has shown that the AI’s computer use works." }
        if self != .lines, can.native == false { return "The AI’s own computer use did not work, so Astro uses its own way. Test again to check it once more." }
        if !sendsPictures, drive(can) == .native { return "The AI’s own computer use needs pictures. They are off, so Astro uses its own way." }
        return nil
    }
}

extension HTTPBrain {
    /// Whether Astro knows this AI to have computer use of its own.
    public var offersNative: Bool { nativeFormat(known) != nil }

    /// Applies what the user picked to what is known about this AI. Before a test nothing is known, so nothing changes.
    public func apply(_ choice: DriveChoice) {
        guard var can = store.get(address: baseURL, model: model) else { return }
        let drive = choice.drive(can)
        guard drive != can.drive ?? .lines else { return }
        if drive == .native {
            guard let format = nativeFormat(can) else { return }
            if format != can.format { (can.format, can.thinking, can.streams) = (format, .effort, true) }
        } else if !isOwnAddress, can.format != fresh.format {
            // Astro's lines were tested in the usual format.
            (can.format, can.thinking, can.streams) = (fresh.format, .effort, true)
        }
        can.drive = drive
        remember(can)
    }

    /// The same report with the way that is used now.
    public func steered(_ report: ConnectionReport, by choice: DriveChoice) -> ConnectionReport {
        guard report.works else { return report }
        var r = report
        r.drive = known.drive ?? .lines
        r.isChosen = r.native == true && choice != .automatic
        return r
    }
}

extension Provider {
    /// One model from a service's list for someone who doesn't know any. The user still has to say yes to it.
    public func suggestion(from models: [String]) -> String? {
        if !defaultModel.isEmpty, models.contains(defaultModel) { return defaultModel }
        // These answer with sounds, pictures or numbers, not with steps.
        let others = ["embed", "whisper", "tts", "rerank", "moderation", "transcribe", "image", "audio", "realtime"]
        let usable = models.filter { m in !others.contains { m.lowercased().contains($0) } }
        // Made for working on a screen, as far as Astro knows. The newest quick one comes first.
        let able = usable.filter { m in
            let bare = m.split(separator: "/").last.map { String($0) } ?? m
            return ClaudeFormat.hasNative(model: bare) || GeminiFormat.hasNative(model: bare) || OpenAIResponsesFormat.hasNative(model: bare)
        }
        let quick = able.filter { $0.contains("flash") }
        let newest = (quick.isEmpty ? able : quick).max { $0.compare($1, options: .numeric) == .orderedAscending }
        if let newest { return newest }
        // Among the others, one whose name says that it sees.
        return usable.first { m in ["vl", "vision", "llava"].contains { m.lowercased().contains($0) } } ?? usable.first
    }
}
