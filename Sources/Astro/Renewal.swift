import AppKit
import AstroCore

/// Looks for older copies of Astro when it starts, and takes their place.
@MainActor
enum Renewal {
    private nonisolated static let copies = OldCopies()
    private static let told = "copies.replaced", failed = "copies.stayed"

    private static var me: OldCopies.Copy? { copies.read(Bundle.main.bundleURL) }
    private static var others: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: OldCopies.id).filter { $0.processIdentifier != getpid() && !$0.isTerminated }
    }

    /// Before anything of Astro is on the screen. False when a copy in the right place was opened, and this one quits.
    /// Each step that could wait for something has a limit. After it, Astro just starts.
    static func begin() async -> Bool {
        guard let me else { return true }
        let near = copies.inApplications() + others.compactMap(\.bundleURL), before = tried(me)
        guard var plan = await within(10, { () -> OldCopies.Plan in
            copies.clearLeftovers()
            return copies.plan(for: me, among: near)
        }) else { return true }
        // What macOS did not allow once is not tried at each start.
        plan.older.removeAll { before.contains($0.url.path) }
        if let p = plan.place, before.contains(p.url.path) { plan.place = nil }
        guard !plan.isEmpty else { return true }
        // An older Astro that runs ends as if the user had quit it. If it does not, its files stay as they are.
        await end(plan.older)
        let running = Set(others.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path })
        plan.older.removeAll { running.contains($0.url.path) }
        if let p = plan.place, running.contains(p.url.path) { plan.place = nil }
        guard let r = await within(60, { [plan] in copies.carryOut(plan, for: me) }) else { return true }
        note(r, me)
        guard let home = r.movedTo else { return true }
        let new = await within(20, { @MainActor () -> pid_t? in
            let how = NSWorkspace.OpenConfiguration()
            how.createsNewApplicationInstance = true
            return try? await NSWorkspace.shared.openApplication(at: home, configuration: how).processIdentifier
        })
        guard let new = new ?? nil, new != getpid(), NSRunningApplication(processIdentifier: new)?.isTerminated == false else { return true }
        _ = await within(20, { copies.leave(me, for: home) })
        return false
    }

    /// Later and in the background: copies in Downloads that macOS knows of.
    static func finish(_ astro: Controller) async {
        tell(astro)
        guard let me else { return hint(astro) }
        let known = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: OldCopies.id), before = tried(me)
        let running = others.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path }
        // macOS can run a downloaded app from a hidden place, and then nobody knows which file it is.
        guard !running.contains(where: { $0.contains("/AppTranslocation/") }) else { return }
        let r = await Task.detached {
            var plan = copies.plan(for: me, among: known)
            // Astro is open by now, so it stays where it is.
            plan.place = nil
            plan.older.removeAll { running.contains($0.url.path) || before.contains($0.url.path) || copies.isInApplications($0.url) }
            return copies.carryOut(plan, for: me)
        }.value
        note(r, me)
        tell(astro)
    }

    /// The answer, or nil when it takes too long.
    private static func within<T: Sendable>(_ seconds: Double, _ job: @escaping @Sendable () async -> T) async -> T? {
        let (answers, answer) = AsyncStream.makeStream(of: T?.self)
        Task.detached { answer.yield(await job()) }
        Task.detached {
            try? await Task.sleep(for: .seconds(seconds))
            answer.yield(nil)
        }
        for await a in answers { return a }
        return nil
    }

    private static func end(_ old: [OldCopies.Copy]) async {
        let paths = Set(old.map(\.url.path))
        let all = others.filter { $0.bundleURL.map { paths.contains($0.resolvingSymlinksInPath().path) } == true }
        for a in all { a.terminate() }
        for _ in 0..<50 where all.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// The older copies that this version could not move before.
    private static func tried(_ me: OldCopies.Copy) -> Set<String> {
        let start = me.version.description + " "
        return Set((UserDefaults.standard.stringArray(forKey: failed) ?? []).filter { $0.hasPrefix(start) }.map { String($0.dropFirst(start.count)) })
    }

    /// Kept until it can be told, which may be after Astro opened from its new place.
    private static func note(_ r: OldCopies.Result, _ me: OldCopies.Copy) {
        let d = UserDefaults.standard
        if !r.replaced.isEmpty { d.set(OldCopies.Version.list(r.replaced), forKey: told) }
        guard !r.stayed.isEmpty else { return }
        let all = tried(me).union(r.stayed.map(\.url.path))
        d.set(all.sorted().map { me.version.description + " " + $0 }, forKey: failed)
        d.set(r.stayed[0].url.path, forKey: failed + ".new")
    }

    private static func tell(_ astro: Controller) {
        let d = UserDefaults.standard
        if let old = d.string(forKey: told) {
            d.removeObject(forKey: told)
            astro.showNote("Astro is up to date", "It took the place of version \(old), which is in the Trash.")
        }
        if let path = d.string(forKey: failed + ".new") {
            d.removeObject(forKey: failed + ".new")
            astro.show(problem: "An older Astro is still on this Mac", help: "macOS did not let Astro move it. Please move it to the Trash yourself: \((path as NSString).abbreviatingWithTildeInPath)")
        }
    }

    /// A fresh download runs from a hidden place until the user moves it, so it can't take the place of an older one by itself.
    private static func hint(_ astro: Controller) {
        guard Bundle.main.bundlePath.contains("/AppTranslocation/"),
              let mine = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(OldCopies.Version.init),
              copies.inApplications().compactMap(copies.read).contains(where: { $0.version < mine }) else { return }
        astro.show(problem: "An older Astro is in Applications", help: "Quit Astro, drag the new one to Applications and choose Replace.")
    }
}
