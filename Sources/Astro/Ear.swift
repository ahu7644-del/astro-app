import AVFoundation
import AstroCore
import Speech

/// Listens with the Mac's own speech recognition. Sound never leaves this Mac.
/// The microphone can stay open over many requests, one utterance after another.
@MainActor
final class Ear {
    private final class Utterance {
        let request = SFSpeechAudioBufferRecognitionRequest()
        var task: SFSpeechRecognitionTask?
        var words = Transcript()
        var ended = false
    }

    /// Hands sound from the audio thread to the utterance that is being spoken.
    private final class Feed: @unchecked Sendable {
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?
        /// The first sound, until there is a request to take it.
        private var early: [AVAudioPCMBuffer] = []
        private var keeps = false
        func keep() { lock.withLock { (request, early, keeps) = (nil, [], true) } }
        func point(at r: SFSpeechAudioBufferRecognitionRequest?) {
            lock.withLock {
                (request, keeps) = (r, false)
                for b in early { r?.append(b) }
                early = []
            }
        }
        func add(_ b: AVAudioPCMBuffer) {
            // The engine may use its buffer again, so what waits is a copy.
            lock.withLock { if let request { request.append(b) } else if keeps, early.count < 200, let c = b.copied { early.append(c) } }
        }
    }

    private let engine = AVAudioEngine()
    private let feed = Feed()
    private var recognizer: SFSpeechRecognizer?
    private var current: Utterance?
    private var heard: (String) -> Void = { _ in }
    private var session = 0
    private var tapped = false
    private var ask: @MainActor (Double) async -> [String] = { _ in [] }
    private var likely: [String] = []

    func expect(_ words: @escaping @MainActor (Double) async -> [String]) { ask = words }

    /// For the next utterance. The window in front may be another one by then.
    private func refresh() {
        let mine = session
        Task {
            let words = await ask(1.5)
            if mine == session, !words.isEmpty { likely = words }
        }
    }

    func start(heard: @escaping (String) -> Void, level: @escaping @MainActor (Double) -> Void) async throws {
        cancel()
        let mine = session
        guard await Self.askForSpeech() else { throw BrainError("Allow Speech Recognition for Astro in System Settings") }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw BrainError("Allow the Microphone for Astro in System Settings") }
        guard mine == session else { return }
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else {
            throw BrainError("Turn on Dictation in Keyboard settings so this Mac can understand speech")
        }
        self.recognizer = recognizer
        self.heard = heard
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw BrainError("No microphone found") }
        // The microphone is open at once, and nothing said in the first moment is lost.
        feed.keep()
        Self.tap(input, format, feed) { value in Task { @MainActor in level(value) } }
        tapped = true
        engine.prepare()
        do { try engine.start() } catch {
            cancel()
            throw BrainError("The microphone could not start")
        }
        let words = await ask(0.25)
        guard mine == session else { return }
        likely = words
        begin()
    }

    private func begin() {
        guard let recognizer else { return }
        let u = Utterance()
        u.request.requiresOnDeviceRecognition = true
        u.request.shouldReportPartialResults = true
        u.request.contextualStrings = likely.isEmpty ? Vocabulary.pick(open: [], screen: [], apps: AppFinder.shared.names) : likely
        current = u
        feed.point(at: u.request)
        u.task = Self.recognize(recognizer, u.request) { [weak self, weak u] text, closes, final in
            Task { @MainActor in
                guard let self, let u else { return }
                if let text, !text.isEmpty {
                    u.words.add(text, closes: closes, last: final)
                    if self.current === u { self.heard(u.words.text) }
                }
                guard final else { return }
                u.ended = true
                // Recognition gives up after a long silence. Start afresh while the microphone is open.
                if self.current === u, u.words.text.isEmpty, self.engine.isRunning {
                    try? await Task.sleep(for: .milliseconds(200))
                    if self.current === u, self.engine.isRunning { self.begin() }
                }
            }
        }
    }

    /// Takes what was said and goes on listening for the next request.
    func next() -> String {
        let old = current
        begin()
        old?.request.endAudio()
        old?.task?.finish()
        refresh()
        return old?.words.text ?? ""
    }

    /// Stops listening and gives everything that was said.
    func finish() async -> String {
        guard let u = current else { return "" }
        let mine = session
        silence()
        u.request.endAudio()
        for _ in 0..<30 where !u.ended && mine == session { try? await Task.sleep(for: .milliseconds(20)) }
        guard mine == session else { return "" }
        cancel()
        return u.words.text
    }

    func cancel() {
        session += 1
        silence()
        current?.task?.cancel()
        current = nil
    }

    private func silence() {
        feed.point(at: nil)
        if tapped { engine.inputNode.removeTap(onBus: 0) }
        tapped = false
        if engine.isRunning { engine.stop() }
    }

    // These hand over callbacks that run on other threads, so they stay off the main actor.
    private nonisolated static func askForSpeech() async -> Bool {
        await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    }

    private nonisolated static func tap(_ node: AVAudioInputNode, _ format: AVAudioFormat, _ feed: Feed,
                                        _ level: @escaping @Sendable (Double) -> Void) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            feed.add(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let loudness = 20 * log10(max(sqrt(sum / Float(buffer.frameLength)), 0.000_01))
            level(Double(min(max((loudness + 50) / 40, 0), 1)))
        }
    }

    private nonisolated static func recognize(_ r: SFSpeechRecognizer, _ q: SFSpeechAudioBufferRecognitionRequest,
                                              _ heard: @escaping @Sendable (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        r.recognitionTask(with: q) { result, error in
            // Only a part that is closed has these details.
            heard(result?.bestTranscription.formattedString, result?.speechRecognitionMetadata != nil, error != nil || result?.isFinal == true)
        }
    }
}

private extension AVAudioPCMBuffer {
    var copied: AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength), let from = floatChannelData, let to = c.floatChannelData else { return nil }
        c.frameLength = frameLength
        let count = Int(frameLength) * (format.isInterleaved ? Int(format.channelCount) : 1)
        for i in 0..<(format.isInterleaved ? 1 : Int(format.channelCount)) { to[i].update(from: from[i], count: count) }
        return c
    }
}
