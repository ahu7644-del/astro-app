import AppKit
import AstroCore
import SwiftUI

/// Turns sound into words. The app listens for real, tests bring a stand-in.
@MainActor
protocol Listening: AnyObject {
    func start(heard: @escaping (String) -> Void, level: @escaping @MainActor (Double) -> Void) async throws
    func next() -> String
    func finish() async -> String
    func cancel()
    /// Where to ask for names that the user may say. It gets the seconds there are for an answer.
    func expect(_ words: @escaping @MainActor (Double) async -> [String])
}
extension Listening { func expect(_ words: @escaping @MainActor (Double) async -> [String]) {} }
extension Ear: Listening {}

/// What the controller needs from the Mac, next to eyes and hands.
@MainActor
protocol Hands: Body {
    var sendsPictures: Bool { get set }
    var neverLook: [String] { get set }
    var releaseKeyboard: () -> Void { get set }
    var stepAside: (Bool) -> Void { get set }
    /// Tells where the field in use and the control are that Astro is about to press.
    var keepClear: (_ field: CGRect?, _ next: CGRect?) -> Void { get set }
    func quickLook() async throws -> AstroCore.Scene
    func userActed(waits: Bool, switches: Bool)
    func hidePointer()
    /// Names that the user may say next.
    func likelyWords(within seconds: Double) async -> [String]
}
extension Hands { func likelyWords(within seconds: Double) async -> [String] { [] } }
extension MacBody: Hands { func hidePointer() { pointer.hide() } }

/// Everything outside Astro that it works with.
@MainActor
struct Parts {
    var ear: Listening = Ear()
    var mac: Hands = MacBody()
    var store = UserDefaults.standard
    var logs = RunStore()
    var apps = AppFinder.shared.names
    var canControl: () -> Bool = { Permissions.canControl }
    var canSee: () -> Bool = { Permissions.canSee }
    /// Takes the place of the AI the user picked.
    var brain: Brain?
}

/// Connects the panel, the voice and the agent.
@MainActor
final class Controller: ObservableObject {
    enum Phase: Equatable { case resting, listening, working, asking, held, finished, problem }
    /// A permission that is missing right now.
    enum Need: Equatable { case control, sight }
    enum Connection: Equatable { case unknown, testing, good(milliseconds: Int), bad(String) }

    // What the panel shows.
    @Published private(set) var phase: Phase = .resting
    /// The user's words while they talk, or the newest thing that Astro said. The bar shows neither.
    private(set) var line = ""
    /// What Astro does right now.
    private(set) var doing = ""

    /// Everything Astro says, in bubbles on the screen.
    var board = Board() {
        didSet {
            if board.bubbles != oldValue.bubbles { showBubbles(board.bubbles) }
            if board.isTiming, clock == nil { runClock() }
        }
    }
    var showBubbles: ([Bubble]) -> Void = { _ in }
    /// The mouse is over a bubble, so nothing goes away.
    var isReading = false
    /// An answer is still being written, so its time to read has not begun.
    var isWriting = false
    private var clock: Task<Void, Never>?
    @Published var style = BubbleStyle() {
        didSet {
            store.set(style.size.rawValue, forKey: "bubbles.size")
            store.set(style.look.rawValue, forKey: "bubbles.look")
            store.set(style.showsProgress, forKey: "bubbles.progress")
            if !style.showsProgress { board.progress(nil) }
            showBubbles(board.bubbles)
        }
    }
    /// The user closed the hint about Screen Recording.
    private var knowsItIsBlind = false
    /// The small pointer next to the user's own.
    @Published var showsCompanion: Bool { didSet { store.set(showsCompanion, forKey: "companion") } }
    @Published private(set) var level: Double = 0
    @Published private(set) var micOpen = false
    /// Shown with a button to the right setting.
    @Published private(set) var need: Need?
    @Published var typed = ""

    // What the window shows.
    @Published private(set) var connection = Connection.unknown
    /// What the last test found. Nil before it, and after every change of the connection.
    @Published private(set) var report: ConnectionReport?
    /// Every request of the last 14 days, the newest first. Kept on this Mac only.
    @Published private(set) var runs: [RunLog] = []

    // The user's choices.
    @Published var providerID: String { didSet { store.set(providerID, forKey: "provider"); loadChoice(); connectionChanged() } }
    // A text field also writes when nothing changed, and that must not throw a test away.
    @Published var model = "" { didSet { store.set(model, forKey: "model." + providerID); if model != oldValue { connectionChanged() } } }
    @Published var address = "" { didSet { store.set(address, forKey: "address." + providerID); if address != oldValue { connectionChanged() } } }
    @Published var effort: Effort { didSet { store.set(effort.rawValue, forKey: "effort") } }
    @Published var sendsPictures: Bool { didSet { store.set(sendsPictures, forKey: "pictures"); mac.sendsPictures = sendsPictures } }

    /// Apps, sites and window names Astro never looks at, next to the built-in ones.
    @Published var neverLook: [String] { didSet { store.set(neverLook, forKey: "neverLook"); mac.neverLook = neverLook } }
    /// Leaves out the smaller questions. Off until the user turns it on, and only the window can do that.
    @Published var isAuto: Bool { didSet { store.set(isAuto, forKey: "auto"); refused = false } }
    /// Leaves out every question. Off until the user turns it on, and only a click in the window can do that.
    @Published private(set) var hasFullAccess: Bool { didSet { store.set(hasFullAccess, forKey: "fullAccess") } }
    /// When Astro asks before a step.
    enum Asking: CaseIterable { case usually, less, never }
    var asking: Asking {
        get { hasFullAccess ? .never : isAuto ? .less : .usually }
        set { (hasFullAccess, isAuto) = (newValue == .never, newValue == .less) }
    }
    /// The user said no or stopped Astro. From then on auto mode leaves out no question, until a click on "Go ahead".
    private var refused = false
    /// Also a no before any question is there: the AI may still go for that step.
    private func mind(_ text: String) { if isAuto, Speech.saysNo(text) { refused = true } }
    /// While paused, Astro does not listen, look or act.
    @Published var paused = false { didSet { if paused { stop(); set(.resting, "") } } }

    var releaseKeyboard: () -> Void = {} { didSet { mac.releaseKeyboard = releaseKeyboard } }
    var openWindow: () -> Void = {}
    var hideBar: () -> Void = {}
    var stepAside: (Bool) -> Void = { _ in } { didSet { mac.stepAside = stepAside } }
    var keepClear: (CGRect?, CGRect?) -> Void = { _, _ in } { didSet { mac.keepClear = keepClear } }

    private let store: UserDefaults
    private let ear: Listening
    private let mac: Hands
    private let canControl: () -> Bool, canSee: () -> Bool
    private let givenBrain: Brain?
    private var shortcuts = Shortcuts(apps: [])
    private var agent: Agent?
    /// What "it" may mean in the next request.
    private var last: Before?
    private let logs: RunStore
    /// Writes down the request that is being spoken or worked on.
    private var recorder: RunRecorder?
    /// What a ChatGPT plan uses when the user picked no model.
    private var usualModel = ""
    private var job: Task<Void, Never>?
    /// Which job is current, so an old one that ends late changes nothing.
    private var jobID = 0
    /// Every simple request and early step that has not ended, also older ones, so that a stop reaches all of them.
    private struct Running { let cancel: () -> Void; let log: RunRecorder? }
    private var running: [UUID: Running] = [:]
    private var answer: CheckedContinuation<Bool, Never>?
    private var question = ""
    private var openBrain: Brain?
    private var fade: Task<Void, Never>?
    private var monitors: [Any] = []
    private var lastEscape = Date.distantPast

    /// A step that began from the first words. `whole` is set when those words were a full request.
    private struct First { let whole: String?; let task: Task<String?, Never> }
    private var first: First?
    private var held = false
    private var talkID = 0
    private var said = ""
    /// The AI was told that `said` is all. The ear keeps the sentence open a little longer, in case more words come.
    private var isTold = false
    /// The newest words of the user, to see whether they want to be shown a spot.
    private var wish = ""
    private var words = SteadyWords()
    private var pause: Task<Void, Never>?

    var provider: Provider { Provider.named(providerID) }
    var working: Bool { job != nil }
    var isReady: Bool {
        if givenBrain != nil { return true }
        if provider.wire == .codex { return CodexBrain.find() != nil }
        return !model.isEmpty && (!provider.needsKey || key != nil)
    }
    /// Where requests go, in words the user can check.
    var destination: String {
        if provider.wire == .codex { return "OpenAI, through Codex on this Mac" }
        return URL(string: provider.id == "custom" ? address : provider.baseURL)?.host ?? "No address yet"
    }

    init(_ given: Parts? = nil) {
        let parts = given ?? Parts()
        let d = parts.store
        (store, ear, mac, logs, givenBrain) = (d, parts.ear, parts.mac, parts.logs, parts.brain)
        (canControl, canSee) = (parts.canControl, parts.canSee)
        providerID = d.string(forKey: "provider") ?? (CodexBrain.find() != nil ? "chatgpt" : "openai")
        sendsPictures = d.object(forKey: "pictures") as? Bool ?? true
        effort = d.string(forKey: "effort").flatMap(Effort.init) ?? .fast
        neverLook = d.stringArray(forKey: "neverLook") ?? []
        isAuto = d.bool(forKey: "auto")
        // The switch is not in the window yet: too many ways to take an order back still get past it. Tests turn it on.
        hasFullAccess = given != nil && d.bool(forKey: "fullAccess")
        showsCompanion = d.object(forKey: "companion") as? Bool ?? true
        mac.sendsPictures = sendsPictures
        mac.neverLook = neverLook
        ear.expect { [weak mac] in await mac?.likelyWords(within: $0) ?? [] }
        style.size = d.string(forKey: "bubbles.size").flatMap(BubbleStyle.Size.init) ?? .normal
        style.look = d.string(forKey: "bubbles.look").flatMap(BubbleStyle.Look.init) ?? .automatic
        style.showsProgress = d.object(forKey: "bubbles.progress") as? Bool ?? true
        loadChoice()
        shortcuts = Shortcuts(apps: parts.apps)
        runs = logs.load()
        moveOldKey()
    }

    // MARK: - The log

    private func newRecorder() -> RunRecorder {
        let model = provider.shortName + ", " + (self.model.isEmpty ? (usualModel.isEmpty ? "its usual model" : usualModel) : self.model)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let r = RunRecorder(model: model, version: version, after: recorder) { [weak self] log in
            guard let self else { return }
            if let i = runs.firstIndex(where: { $0.id == log.id }) { runs[i] = log } else {
                runs.insert(log, at: 0)
                let oldest = Date().addingTimeInterval(-Double(RunStore.days) * 86_400)
                let old = runs.filter { $0.started < oldest }.map(\.id)
                if !old.isEmpty { delete(old) }
            }
            logs.save(log)
        }
        recorder = r
        board.begin()
        if missing == .sight, !knowsItIsBlind {
            board.problem("I can’t see your screen, only read its text", help: "Allow Screen Recording for Astro, then open Astro again. Without it I can miss things.", offer: .allow)
        }
        r.lacks([canControl() ? nil : "Accessibility", canSee() ? nil : "Screen Recording"].compactMap { $0 })
        return r
    }

    // MARK: - Permissions

    /// Checked when the user starts, not after they said everything.
    private func checkPermissions() -> Bool {
        need = missing
        guard need == .control else { return true }
        show(problem: "I can’t press or type yet", help: "Switch Astro on under Accessibility in System Settings. Then ask me again.", offer: .allow)
        return false
    }

    private var missing: Need? { !canControl() ? .control : sendsPictures && !canSee() ? .sight : nil }

    func allow() {
        if need == .control { Permissions.askForControl(); Permissions.open("Privacy_Accessibility") } else { Permissions.askToSee() }
        need = nil
    }

    /// Nothing can be added to a log that ended, so more work gets a new one.
    private func openRecorder() -> RunRecorder { recorder.flatMap { $0.log.ended == nil ? $0 : nil } ?? newRecorder() }

    func delete(_ ids: [UUID]) {
        logs.delete(ids)
        runs.removeAll { ids.contains($0.id) }
    }

    private func loadChoice() {
        model = store.string(forKey: "model." + providerID) ?? provider.defaultModel
        address = store.string(forKey: "address." + providerID) ?? provider.baseURL
    }

    // MARK: - The AI

    func connectionChanged() {
        // A test of the old choice says nothing about the new one.
        test?.cancel()
        test = nil
        report = nil
        openBrain = nil
        last = nil  // It was said to another service.
        connection = .unknown
    }
    private var test: Task<Void, Never>?

    /// The key for the service and address in use.
    var key: String? { provider.keyName(address: address).flatMap(Keychain.read) }
    /// Saves a key for the service and address in use. An empty one removes it.
    func save(key: String) -> Bool {
        guard let name = provider.keyName(address: address) else { return false }
        defer { connectionChanged() }
        return Keychain.save(key, for: name)
    }
    /// Before 0.9.0 the key of the user's own service was kept without its address. It belongs to the one that is saved now.
    private func moveOldKey() {
        guard givenBrain == nil, let saved = store.string(forKey: "address.custom"), !store.bool(forKey: "keyHasAddress"),
              let name = Provider.named("custom").keyName(address: saved) else { return }
        if let old = Keychain.read("custom") {
            guard Keychain.read(name) != nil || Keychain.save(old, for: name) else { return }
            Keychain.save("", for: "custom")
        }
        store.set(true, forKey: "keyHasAddress")
    }

    private func httpBrain(withKey: Bool = true) -> HTTPBrain {
        // Only the user's own service has an address to edit.
        HTTPBrain(wire: provider.wire, baseURL: provider.id == "custom" ? address : provider.baseURL, model: model,
                  key: withKey ? key ?? "" : "")
    }

    private func rawBrain() -> Brain {
        if let b = givenBrain ?? openBrain { return b }
        let b: Brain
        if provider.wire == .codex { b = CodexBrain(model: model) } else {
            let http = httpBrain()
            http.apply(driveChoice)
            b = http
        }
        openBrain = b
        return b
    }

    /// What Astro found out about this AI. Nil for the ChatGPT plan, which works in a way of its own.
    var known: Capabilities? { provider.wire == .codex ? nil : httpBrain(withKey: false).known }
    /// Whether there are two ways to choose from.
    var offersNative: Bool { provider.wire != .codex && httpBrain(withKey: false).offersNative }
    /// How this AI controls the Mac. Kept for each service and model.
    var driveChoice: DriveChoice {
        get { DriveChoice(rawValue: store.string(forKey: driveKey) ?? "") ?? .automatic }
        set {
            objectWillChange.send()
            store.set(newValue.rawValue, forKey: driveKey)
            guard provider.wire != .codex else { return }
            let http = httpBrain(withKey: false)
            http.apply(newValue)
            report = report.map { http.steered($0, by: newValue) }
        }
    }
    private var driveKey: String { "drive.\(providerID).\(model)" }

    /// What is missing before a test makes sense, in the order of the page. Nil when nothing is.
    var toDo: String? {
        if givenBrain != nil { return nil }
        if provider.wire == .codex { return isReady ? nil : "Install OpenAI’s Codex first." }
        if provider.id == "custom", address.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter the address first." }
        if provider.needsKey, key == nil { return "Paste your key first." }
        return model.isEmpty ? "Pick a model first." : nil
    }

    private func brain() -> Brain {
        let asked = [providerID, model, address]
        return WatchedBrain(rawBrain()) { [weak self] result in
            Task { @MainActor in
                guard let self, asked == [self.providerID, self.model, self.address] else { return }
                switch result {
                case .success(let t): self.connection = .good(milliseconds: Int(t / .milliseconds(1)))
                case .failure(let e): self.connection = .bad(e.localizedDescription)
                }
            }
        }
    }

    /// Opens the connection before it is needed.
    func warmUp() {
        guard isReady else { return }
        let b = rawBrain()
        if let codex = b as? CodexBrain { Task { usualModel = await codex.usualModel() } }
        (b as? HTTPBrain)?.warmUp()
    }

    func models() async throws -> [String] {
        if let codex = rawBrain() as? CodexBrain { return try await codex.models() }
        return try await httpBrain().models()
    }

    /// Nil when the connected AI has no sign-in of its own.
    func signedIn() async -> Bool? { try? await (rawBrain() as? CodexBrain)?.isSignedIn() }

    func signIn() async {
        guard let codex = rawBrain() as? CodexBrain else { return }
        do {
            try await codex.signIn { url in Task { @MainActor in NSWorkspace.shared.open(url) } }
            testConnection()
        } catch is CancellationError {} catch { connection = .bad(error.localizedDescription) }
    }

    func signOut() async {
        try? await (rawBrain() as? CodexBrain)?.signOut()
        connectionChanged()
    }

    /// Tries the AI on a made-up screen, with the thinking the user picked. Nothing on the Mac is touched or shown to it.
    func testConnection() {
        test?.cancel()
        report = nil
        if let toDo { connection = .bad(toDo); return }
        connection = .testing
        let b = rawBrain(), effort = effort
        test = Task {
            var found = await ConnectionTest.run(brain: b, effort: effort)
            // The user picked something else in the meantime, or pressed Test again.
            guard !Task.isCancelled else { return }
            if let http = b as? HTTPBrain {
                http.apply(driveChoice)
                found = http.steered(found, by: driveChoice)
            }
            report = found
            if let problem = found.problem { connection = .bad(problem) } else {
                connection = .good(milliseconds: Int((found.secondsToFirstStep ?? 0) * 1000))
            }
        }
    }

    // MARK: - Talking

    /// Hold the shortcut to talk.
    func hold() {
        guard !micOpen, !paused, checkPermissions() else { return }
        held = true
        openMicrophone()
    }

    func letGo() {
        guard held else { return }
        held = false
        micOpen = false
        pause?.cancel()
        let started = first, before = said, id = talkID
        Task {
            let text = await ear.finish()
            guard id == talkID else {
                // The microphone was clicked meanwhile. The work still has to hear that these words are over.
                if said.isEmpty, let agent, agent.isTalking { agent.hear(text.isEmpty ? before : text, finished: true) }
                return
            }
            level = 0
            nextUtterance()
            complete(text.isEmpty ? before : text, started)
        }
    }

    /// The microphone button keeps listening, also while Astro works.
    func toggleMicrophone() {
        if micOpen { closeMicrophone(); settle() } else if !paused, checkPermissions() { openMicrophone() }
    }

    private func openMicrophone() {
        micOpen = true
        talkID += 1
        let id = talkID
        nextUtterance()
        set(.listening, "Listening")
        warmUp()
        Task {
            do {
                try await ear.start(heard: { [weak self] in self?.heard($0) }, level: { [weak self] in self?.level = $0 })
                // It was closed while macOS was still asking for permission.
                if id == talkID, !micOpen, !held { ear.cancel() }
            } catch {
                guard id == talkID else { return }
                closeMicrophone()
                show(problem: error.localizedDescription, help: "Look at Microphone and Speech on the Permissions page.", offer: .settings)
            }
        }
        if !held { listenOrClose(id) }
    }

    private func closeMicrophone() {
        micOpen = false
        held = false
        talkID += 1
        pause?.cancel()
        ear.cancel()
        level = 0
        if !said.isEmpty, !isTold { agent?.hear("", finished: true) }
        if agent == nil, !working {
            let (early, log) = (first?.task, recorder)
            Task {
                _ = await early?.value
                log?.finish(.stopped, "The microphone was closed.")
            }
        }
        nextUtterance()
    }

    /// An open microphone that nobody uses is closed.
    private func listenOrClose(_ id: Int) {
        pause = Task {
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, id == talkID, micOpen else { return }
            if working { listenOrClose(id) } else { closeMicrophone(); settle() }
        }
    }

    private func nextUtterance() {
        // Also words that nobody will work out anymore, because the microphone was closed.
        mind(said)
        said = ""
        isTold = false
        words = SteadyWords()
        first = nil
        if !style.showsProgress { board.progress(nil) }
    }

    /// The words so far are dealt with, so whatever comes next is a new request.
    private func dropWords() {
        guard !said.isEmpty else { return }
        pause?.cancel()
        // The user let go of the shortcut, and the last words are still on their way.
        if micOpen { _ = ear.next() } else { talkID += 1; level = 0 }
        nextUtterance()
        if micOpen, !held { listenOrClose(talkID) }
    }

    /// The sentence sounds complete, so the AI need not wait for the whole silence.
    private func tellDone() {
        // A question or a pause is only answered at the real end of the sentence.
        guard let agent, !waitsForContinue, answer == nil, !BubbleWish.mayCome(said, showing: showsAnswer) else { return }
        isTold = true
        // The AI's steps may start now, so a no has to count before that.
        mind(said)
        agent.hear(said, finished: true)
        if !style.showsProgress { board.progress(nil) }
        set(.working, doing.isEmpty ? "Working" : doing)
    }

    private func heard(_ partial: String) {
        guard micOpen else { return }
        if isTold {
            // Only written differently, such as with a full stop.
            if Speech.words(partial) == Speech.words(said) { said = partial; return }
            // The user goes on, so nothing may end or ask until they finish.
            isTold = false
            agent?.hear(said, finished: false)
        }
        if said.isEmpty {
            if let agent { agent.beginHearing() } else { _ = newRecorder() }
        }
        (said, wish) = (partial, partial)
        agent?.goesOn(partial)
        if phase == .listening { line = partial } else { set(.listening, partial) }
        board.progress(partial)
        if first == nil, !working, let action = shortcuts.early(partial) { start(action, whole: nil) }
        if let settled = words.add(partial) { live(settled, paused: false) }
        pause?.cancel()
        let id = talkID
        pause = Task {
            // Any new word cancels this and starts it again.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, id == talkID else { return }
            if first == nil, !working, !BubbleWish.mayCome(said, showing: showsAnswer), let action = shortcuts.certain(said) {
                start(action, whole: Shortcuts.tidy(said), looks: { if case .scroll = action { true } else { false } }())
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, id == talkID else { return }
            if let settled = words.pause() { live(settled, paused: true) }
            let quiet = Speech.silence(after: said)
            // Most likely that was all. The AI needs longer to answer than it takes to be sure, so it is asked now.
            if held ? quiet.tell < quiet.end : quiet.end < 1000, !waitsForContinue, answer == nil, !Shortcuts.isStop(said), !BubbleWish.mayCome(said, showing: showsAnswer) {
                agent?.hear(said, finished: false, paused: true, over: true)
            }
            guard !held, micOpen else { return }
            try? await Task.sleep(for: .milliseconds(quiet.tell))
            guard !Task.isCancelled, id == talkID, micOpen else { return }
            if quiet.tell < quiet.end {
                tellDone()
                try? await Task.sleep(for: .milliseconds(quiet.end - quiet.tell))
                guard !Task.isCancelled, id == talkID, micOpen else { return }
            }
            // A longer silence ends the request. The microphone stays open for the next one.
            let text = ear.next(), started = first, told = isTold
            nextUtterance()
            if !told { complete(text, started) }
            listenOrClose(id)
        }
    }

    /// Acts on what is already certain, while the user goes on talking.
    private func live(_ text: String, paused: Bool) {
        if BubbleWish.mayCome(text, showing: showsAnswer) { return }
        // Work goes on while they talk, so a no can't wait for the end of the sentence.
        mind(text)
        if agent == nil { recorder?.heard(text, finished: false) }
        if paused, Shortcuts.isStop(text) { stopWork(); return }
        if let agent { agent.hear(text, finished: false, paused: paused); return }
        guard job == nil, canControl() else { return }
        let plain = Shortcuts.tidy(text)
        if first == nil, paused, let action = shortcuts.whole(text) {
            switch action {
            case .openApp, .openLink: start(action, whole: plain)
            case .scroll: start(action, whole: plain, looks: true)
            default: break
            }
            return
        }
        if first?.whole == plain { return }
        guard isReady, plain.split(separator: " ").count >= 3 else { return }
        startAgent(spoken: text, finished: false, after: first?.task)
    }

    /// `looks` is for steps that depend on what is in front. They are checked again with the real screen.
    private func start(_ action: Action, whole: String?, looks: Bool = false) {
        guard canControl() else { return }
        let nothing = AstroCore.Scene(app: "")
        // Nothing that needs a question starts early. The whole request asks it.
        guard case .go = Safety.check(action, in: nothing) else { return }
        let what = Safety.describe(action, in: nothing)
        doing = what
        let recorder = recorder, key = UUID()
        let task = Task<String?, Never> {
            defer { running[key] = nil }
            guard !Task.isCancelled else { return nil }
            var scene = nothing
            mac.goOn()
            if looks {
                guard let seen = try? await mac.quickLook(), !Task.isCancelled else { return nil }
                scene = seen
                recorder?.saw(scene)
                guard case .go = Safety.check(action, in: scene) else { return nil }
            }
            let began = Date()
            do {
                let effect = try await mac.perform(action, in: scene)
                recorder?.step(action, in: scene, began: began, how: effect.how, .worked)
                return what
            } catch {
                recorder?.step(action, in: scene, began: began, .failed, (error as? CommandError)?.message ?? "It was stopped.")
                return nil
            }
        }
        running[key] = Running(cancel: { task.cancel() }, log: recorder)
        first = First(whole: whole, task: task)
    }

    /// The user finished a request.
    private func complete(_ text: String, _ started: First?) {
        guard !text.isEmpty else {
            agent?.hear("", finished: true)
            if agent == nil { recorder?.finish(.failed, "Astro heard nothing.") }
            if !micOpen, !working { show(problem: "I didn’t hear anything", help: "Hold ⌃⌥Space while you talk, or click the microphone in the bar.") } else { settle() }
            return
        }
        mind(text)
        if Shortcuts.isStop(text) { stopWork(); return }
        if change(text) {
            agent?.hear("", finished: true)
            return
        }
        if let agent {
            agent.hear(text, finished: true)
            goOn()  // Talking to Astro means it may go on.
            answer(false)
            set(.working, doing.isEmpty ? "Working" : doing)
            return
        }
        if let started, started.whole == Shortcuts.tidy(text) {
            answer(false)
            let recorder = recorder, id = jobID
            recorder?.heard(text)
            Task {
                let what = await started.task.value
                if let what { recorder?.finish(.done, what) }
                // After a stop or a newer request it shows nothing and tries nothing again.
                guard id == jobID else { recorder?.finish(.failed, "It did not work."); return }
                if let what {
                    last = Before(asked: text, did: [what])
                    finish(what, brief: true)
                } else if case .scroll? = shortcuts.whole(text), let recorder, !recorder.log.steps.isEmpty {
                    // It may have moved part of the way, so it is not done twice.
                    recorder.finish(.failed, "I could not scroll")
                    show(problem: "I could not scroll", help: "Try it once more, or say it another way.")
                } else { submit(text, log: recorder) }
            }
            return
        }
        submit(text, after: started?.task)
    }

    // MARK: - Working

    func submitTyped() {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        typed = ""
        if t.isEmpty || paused { return }
        mind(t)
        if Shortcuts.isStop(t) {
            dropWords()  // Or they would begin again what was just stopped.
            stopWork()
            return
        }
        if change(t) { return }
        if let agent {
            waitsForContinue = false
            agent.steer(t)
            wish = t
            answer(false)
            set(.working, "Working")
            progress("Got it")
        } else {
            _ = newRecorder()
            submit(t)
        }
    }

    private func submit(_ text: String, after: Task<String?, Never>? = nil, log: RunRecorder? = nil) {
        // Whoever asks for something new no longer wants what an older request asked about.
        answer(false)
        let recorder = log ?? openRecorder()
        recorder.heard(text)
        wish = text
        guard !paused else { return recorder.finish(.stopped, "Astro is paused.") }
        guard checkPermissions() else { return recorder.finish(.failed, "Accessibility is not allowed for Astro.") }
        releaseKeyboard()
        if after == nil, let simple = shortcuts.whole(text) { runSimple(simple, recorder); return }
        guard isReady else {
            recorder.finish(.failed, "No AI is connected.")
            show(problem: "I have no AI to ask yet", help: "Connect one in the Astro window. Opening apps and scrolling work without it.", offer: .settings)
            openWindow()
            return
        }
        set(.working, "Working")
        startAgent(spoken: text, finished: true, after: after)
    }

    private func startAgent(spoken: String, finished: Bool, after: Task<String?, Never>?) {
        job?.cancel()
        jobID += 1
        let id = jobID
        let agent = Agent(brain: brain(), body: mac, effort: effort, recorder: openRecorder(), before: last?.ifFresh(), auto: { [weak self] in self.map { $0.isAuto && !$0.refused } ?? false }, full: { [weak self] in self?.hasFullAccess ?? false }, confirm: { [weak self] in
            guard let self, id == self.jobID else { return false }
            return await self.ask($0, near: self.agent?.asksAbout)
        }, report: { [weak self] in
            if let self, id == self.jobID { self.follow($0) }
        })
        agent.beginHearing()
        agent.hear(spoken, finished: finished)
        self.agent = agent
        waitsForContinue = false
        job = Task {
            let done = await after?.value
            await agent.run(alreadyDone: done ?? nil)
            guard id == jobID else { return }
            last = agent.summary
            job = nil
            self.agent = nil
        }
    }

    private func runSimple(_ action: Action, _ recorder: RunRecorder) {
        jobID += 1
        let id = jobID, key = UUID()
        let task = Task<Void, Never> {
            defer {
                running[key] = nil
                if id == jobID { job = nil }
            }
            var scene = AstroCore.Scene(app: ""), began = Date()
            @MainActor func end(_ problem: String) {
                recorder.step(action, in: scene, began: began, .failed, problem)
                recorder.finish(.failed, problem)
                if id == jobID { job = nil; show(problem: problem, help: "Try it once more, or say it another way.") }
            }
            do {
                try Task.checkCancellation()
                mac.goOn()
                scene = try await mac.quickLook()
                try Task.checkCancellation()
                recorder.saw(scene)
                let what = Safety.describe(action, in: scene)
                switch Safety.check(action, in: scene) {
                case .never(let why): throw CommandError(why)
                case .look: throw CommandError("Astro has to look at the screen first.")
                case .ask where hasFullAccess: break
                case .ask(let summary):
                    // It would take the place of what the user asked for since.
                    guard id == jobID else {
                        recorder.finish(.stopped, "You asked for something else.")
                        return
                    }
                    recorder.waiting(true)
                    let yes = await ask(summary)
                    recorder.waiting(false)
                    guard yes, id == jobID else {
                        recorder.finish(.stopped, "You said no.")
                        if id == jobID { job = nil; settle() }
                        return
                    }
                case .go: break
                }
                try Task.checkCancellation()
                if id == jobID {
                    set(.working, what)
                    progress(what)
                }
                began = Date()
                let effect = try await mac.perform(action, in: scene)
                recorder.step(action, in: scene, began: began, how: effect.how, .worked)
                recorder.finish(.done, what)
                if id == jobID { job = nil; last = Before(asked: what, did: [what]); finish(what, brief: true) }
            } catch let e as CommandError { end(e.message) } catch is UserTookOver { end("You were using your Mac, so I did nothing") } catch { recorder.finish(.stopped) }
        }
        job = task
        running[key] = Running(cancel: { task.cancel() }, log: recorder)
    }

    private func follow(_ event: Event) {
        // While the user talks, their words stay on top and Astro's steps go below.
        let speaking = !said.isEmpty && !isTold
        if event != .held { waitsForContinue = false }
        switch event {
        case .thinking: if !speaking, phase != .working, phase != .asking { set(.working, "Working") }
        case .doing(let t):
            doing = t
            if !speaking { set(.working, t); progress(t) }
        case .saying(let t):
            doing = t
            if !speaking { set(.working, t); progress(t) }
        case .answer(let cards, let whole):
            let circles = Drawing.isWanted(wish)
            board.answer(cards.map { var c = $0; c.circle = c.circle || circles; return c }, whole: whole)
            if whole { doing = cards.map { $0.title + " " + $0.text }.joined(separator: "\n") }
        case .held:
            waitsForContinue = true
            if !speaking { set(.held, Self.pausedText); board.progress(Self.pausedText) }
        case .finished(let t):
            (job, agent) = (nil, nil)
            if isTold { dropWords() }
            // What it said before is on the screen already.
            if !t.isEmpty { board.answer([Card(text: t)], whole: true) }
            finish(t)
        case .failed(let t):
            (job, agent) = (nil, nil)
            if isTold { dropWords() }
            if case .bad = connection { show(problem: t, help: "Look at the connection in Astro, then ask me again.", offer: .settings) } else {
                show(problem: t, help: "Say it another way, or do that part yourself and ask me again.")
            }
        case .stopped:
            (job, agent) = (nil, nil)
            if isTold { dropWords() }
            settle()
        }
    }

    /// The user is done with their own work.
    func goOn() {
        guard waitsForContinue else { return }
        waitsForContinue = false
        board.progress(nil)
        releaseKeyboard()
        set(.working, "Working")
        agent?.resume()
    }
    private var waitsForContinue = false
    private static let pausedText = "Paused while you use your Mac"

    /// Stops the work. An open microphone stays open.
    private func stopWork() {
        if isTold { dropWords() }
        answer(false)
        if working { refused = true }
        first?.task.cancel()
        job?.cancel()
        for r in running.values {
            r.cancel()
            r.log?.finish(.stopped)
        }
        running = [:]
        recorder?.finish(.stopped)
        job = nil
        agent = nil
        waitsForContinue = false
        jobID += 1
        mac.hidePointer()
        settle()
    }

    /// The last step still gets written down.
    func quit() {
        stop()
        logs.waitUntilWritten()
    }

    /// Stops everything.
    func stop() {
        first?.task.cancel()
        closeMicrophone()
        stopWork()
    }

    // MARK: - Asking first

    /// `near` is the control it is about.
    private func ask(_ summary: String, near: CGRect? = nil) async -> Bool {
        answer(false)
        question = summary
        set(.asking, summary)
        board.progress(nil)
        board.ask(summary, near: near)
        return await withCheckedContinuation { answer = $0 }
    }

    /// The user's yes or no. Only the button in the question's bubble says yes.
    func answer(_ yes: Bool) {
        guard let a = answer else { return }
        answer = nil
        refused = !yes
        board.ask(nil)
        releaseKeyboard()
        // The question goes away at once, also after a no.
        set(.working, yes ? question : "Working")
        a.resume(returning: yes)
    }

    // MARK: - Showing

    private func set(_ p: Phase, _ text: String) {
        fade?.cancel()
        withAnimation(Look.motion) { phase = p }
        line = text
        if p != .listening { doing = "" }
    }

    private func progress(_ text: String) { if style.showsProgress { board.progress(text) } }

    /// While Astro works, "the text" is more likely the text it works on.
    private var showsAnswer: Bool { !working && board.bubbles.contains { $0.kind == .answer } }

    /// "Make the text bigger" is about Astro's bubbles, so no AI is asked.
    private func change(_ text: String) -> Bool {
        guard let wish = BubbleWish(text, showing: showsAnswer) else { return false }
        style.apply(wish)
        if agent == nil {
            recorder?.heard(text)
            recorder?.finish(.done, "Changed the bubbles")
            finish("")
        } else { settle() }
        return true
    }

    private func runClock() {
        clock = Task { [weak self] in
            while let self, board.isTiming {
                try? await Task.sleep(for: .milliseconds(100))
                board.tick(0.1, paused: isReading || isWriting || !said.isEmpty || working)
            }
            self?.clock = nil
        }
    }

    func closeBubble(_ b: Bubble) {
        if b.offer == .allow, missing == .sight { knowsItIsBlind = true }
        board.close(b.id)
    }
    func pinBubble(_ b: Bubble) { board.pin(b.id) }
    var hasLastAnswer: Bool { !board.last.isEmpty }
    func showLastAnswer() { board.showLast() }
    func showExample() {
        board.begin()
        board.answer([Card(title: "Answers look like this", text: "One card for each thing, next to the window you are in."),
                      Card(title: "The next one splits off", text: "It begins when the one before it is written.")], whole: true)
    }

    func showNote(_ title: String, _ text: String) {
        board.begin()
        board.answer([Card(title: title, text: text)], whole: true)
    }

    /// Back to what is true now, after a message was shown.
    private func settle() {
        if said.isEmpty, answer == nil, !working { board.progress(nil) }
        if !working { board.settle() }
        if answer != nil { set(.asking, question) } else if waitsForContinue, working { set(.held, Self.pausedText) } else if working { set(.working, "Working") } else if micOpen { set(.listening, "Listening") } else { set(.resting, "") }
    }

    /// `brief` says for a moment what a simple request did. It takes over the bubble that is there, so its words never go blank.
    private func finish(_ text: String, brief: Bool = false) {
        board.settle()
        if brief, style.showsProgress { board.progress(text, for: 2.5) } else if said.isEmpty { board.progress(nil) }
        set(.finished, text)
        rest(after: micOpen ? 2 : 4)
    }

    func show(problem: String, help: String, offer: Bubble.Offer? = nil) {
        board.progress(nil)
        board.problem(problem, help: help, offer: offer)
        set(.problem, problem)
        rest(after: 7)
    }

    private func rest(after seconds: Double) {
        fade = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { settle() }
        }
    }

    // MARK: - The user's own hands

    /// Esc twice stops everything. Moving in with the mouse or keyboard makes Astro wait.
    func watchUserInput() {
        let types: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .flagsChanged]
        let watch: (NSEvent) -> Void = { [weak self] e in
            guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) != MacBody.mark else { return }
            let escape = e.type == .keyDown && e.keyCode == 53
            let modifiers = e.type == .flagsChanged, command = e.modifierFlags.contains(.command), scrolls = e.type == .scrollWheel
            MainActor.assumeIsolated {
                if modifiers { if command { self?.mac.userActed(waits: false, switches: true) }; return }
                self?.mac.userActed(waits: true, switches: !scrolls)
                guard let self, escape else { return }
                if Date().timeIntervalSince(self.lastEscape) < 1 { self.stop() }
                self.lastEscape = Date()
            }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: types, handler: watch) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { e in
            watch(e)
            return e
        }) { monitors.append(m) }
    }
}
