import Foundation

/// Apps and pages Astro never looks at: nothing is read there, no picture is taken, and nothing is pressed or typed.
public enum Privacy {
    static let apps: [String] = [
        "com.1password", "com.agilebits", "com.bitwarden", "com.lastpass", "com.dashlane", "com.apple.passwords", "com.apple.keychainaccess",
        "org.keepassxc", "com.keepassium", "com.markmcguill.strongbox", "com.nordpass", "me.proton.pass", "in.sinew.enpass", "com.keepersecurity",
    ]
    /// Whole words in a browser window's name. Used only when the browser does not tell the address.
    static let words: Set<String> = [
        "bank", "banking", "1password", "bitwarden", "lastpass", "dashlane", "paypal", "venmo", "revolut", "monzo", "hsbc", "barclays",
        "santander", "citibank", "robinhood", "coinbase", "vanguard", "schwab", "chase", "fidelity", "n26", "wealthsimple", "passwords",
    ]
    static let sites: [String] = [
        "chase.com", "wellsfargo.com", "bankofamerica.com", "capitalone.com", "citi.com", "citibank.com", "americanexpress.com", "discover.com",
        "fidelity.com", "wise.com", "binance.com", "kraken.com", "coinbase.com", "robinhood.com", "vanguard.com", "schwab.com", "paypal.com", "venmo.com",
        "revolut.com", "monzo.com", "n26.com", "wealthsimple.com", "santander.com", "santander.co.uk", "hsbc.com", "hsbc.co.uk", "barclays.co.uk",
        "passwords.google.com", "1password.com", "bitwarden.com", "lastpass.com", "dashlane.com", "account.proton.me", "pass.proton.me",
    ]
    static let harmlessBanks: Set<String> = ["foodbank", "bloodbank", "wordbank", "powerbank", "piggybank", "riverbank", "worldbank", "databank", "burbank"]
    /// The first part of their ids, so that beta versions and web apps count too.
    static let browsers = [
        "com.apple.safari", "com.google.chrome", "org.chromium.", "org.mozilla.", "com.microsoft.edgemac", "com.brave.browser", "com.operasoftware.",
        "com.vivaldi.", "company.thebrowser.", "app.zen-browser", "ai.perplexity.comet", "com.duckduckgo.", "com.kagi.", "com.openai.atlas", "net.waterfox",
        "io.gitlab.librewolf", "org.torproject.",
    ]
    public static func isBrowser(_ bundleID: String) -> Bool { browsers.contains { bundleID.lowercased().hasPrefix($0) } }

    /// `added` holds the user's own entries: names of apps, sites, or words in a window's name. "!" before a site allows it.
    public static func hides(app: String, bundleID: String = "", window: String = "", page: String = "", added: [String] = []) -> Bool {
        let bundle = bundleID.lowercased(), host = Self.host(page)
        if apps.contains(where: { bundle.hasPrefix($0) }) { return true }
        func on(_ s: String) -> Bool { host == s || host.hasSuffix("." + s) }
        let allowed = added.contains { $0.hasPrefix("!") && !Self.host(String($0.dropFirst())).isEmpty && on(Self.host(String($0.dropFirst()))) }
        if allowed { return false }
        if sites.contains(where: on) { return true }
        // Many banks have it in their address: examplebank.com, bank.example, example.bank.
        if host.split(separator: ".").contains(where: { $0 == "banking" || ($0.hasSuffix("bank") && !harmlessBanks.contains(String($0))) }) { return true }
        if host.isEmpty, isBrowser(bundle), !words.isDisjoint(with: Safety.words(window)) { return true }
        return added.contains { raw in
            let entry = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if entry.isEmpty || entry.hasPrefix("!") { return false }
            if app.lowercased() == entry || bundle == entry { return true }
            if entry.contains("."), on(Self.host(entry)) { return true }
            let parts = entry.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            return !parts.isEmpty && (" " + window.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " ").contains(" " + parts.joined(separator: " ") + " ")
        }
    }

    static func host(_ address: String) -> String {
        guard !address.isEmpty else { return "" }
        let h = URL(string: address.contains("://") ? address : "https://" + address)?.host?.lowercased() ?? ""
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }
}

/// Gives an AI a limited time for its first words, and for each pause after them.
public struct PatientBrain: Brain {
    let brain: Brain, seconds: Double
    public init(_ brain: Brain, seconds: Double) { (self.brain, self.seconds) = (brain, seconds) }

    public func answer(_ q: BrainRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let last = Clock()
            let work = Task {
                do {
                    for try await piece in brain.answer(q) { last.tick(); out.yield(piece) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            let watch = Task {
                while !Task.isCancelled {
                    let left = seconds - last.age
                    if left <= 0 { return out.finish(throwing: BrainError("The AI did not answer for \(Int(seconds.rounded(.up))) seconds.", passing: true)) }
                    try? await Task.sleep(for: .seconds(left))
                }
            }
            out.onTermination = { _ in work.cancel(); watch.cancel() }
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var at = Date()
        func tick() { lock.withLock { at = Date() } }
        var age: Double { lock.withLock { Date().timeIntervalSince(at) } }
    }
}
