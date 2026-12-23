import Foundation
import Security

/// A new Astro takes the place of older ones, so that macOS never opens the wrong copy.
///
/// It is careful, because this happens on its own: only a real Astro with a lower version number is ever moved, and always to the Trash.
/// It only looks in the Applications folders and in Downloads, so backups, synced folders and copies someone built are left alone.
/// What it can't read or is not sure about stays where it is. An older Astro never touches anything, and Applications is never left without one.
public struct OldCopies: Sendable {
    public static let id = "app.astro.mac"

    /// "0.10.1". Anything else than numbers and dots is no version, so it is never called older.
    public struct Version: Comparable, Sendable, CustomStringConvertible {
        private let parts: [Int]
        public let description: String

        public init?(_ text: String) {
            let all = text.split(separator: ".", omittingEmptySubsequences: false)
            let numbers = all.compactMap { p in p.allSatisfy { ("0"..."9").contains($0) } ? Int(p) : nil }
            guard !numbers.isEmpty, numbers.count == all.count else { return nil }
            (parts, description) = (numbers, text)
        }
        private func part(_ i: Int) -> Int { i < parts.count ? parts[i] : 0 }
        private static func first(_ a: Version, _ b: Version) -> (Int, Int)? {
            (0..<max(a.parts.count, b.parts.count)).map { (a.part($0), b.part($0)) }.first { $0.0 != $0.1 }
        }
        public static func == (a: Version, b: Version) -> Bool { first(a, b) == nil }
        public static func < (a: Version, b: Version) -> Bool { first(a, b).map { $0.0 < $0.1 } ?? false }
    }

    public struct Copy: Equatable, Sendable {
        public let url: URL, version: Version
    }

    public struct Plan: Equatable, Sendable {
        /// Older copies, which go to the Trash.
        public var older: [Copy] = []
        /// The older copy in the Applications folder whose place the new Astro takes, when it was opened from somewhere else.
        public var place: Copy?
        public var isEmpty: Bool { older.isEmpty }
    }

    public struct Result: Sendable {
        public var replaced: [Copy] = [], stayed: [Copy] = []
        /// Where the new Astro is now, when it moved.
        public var movedTo: URL?
    }

    private let applications: [URL], downloads: URL
    private let check: @Sendable (URL) -> Bool
    private let trash: @Sendable (URL) throws -> URL?

    /// Tests use folders and a Trash of their own.
    public init(applications: [URL] = [URL(fileURLWithPath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")],
                downloads: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"),
                check: @escaping @Sendable (URL) -> Bool = OldCopies.isSigned,
                trash: @escaping @Sendable (URL) throws -> URL? = { url in
                    var now: NSURL?
                    try FileManager.default.trashItem(at: url, resultingItemURL: &now)
                    return now as URL?
                }) {
        (self.applications, self.downloads, self.check, self.trash) = (applications.map(Self.plain), Self.plain(downloads), check, trash)
    }

    private static func plain(_ url: URL) -> URL { URL(fileURLWithPath: url.resolvingSymlinksInPath().path) }

    /// The apps directly inside the Applications folders that may be Astro.
    public func inApplications() -> [URL] {
        applications.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") && $0.lowercased().contains("astro") }.map { folder.appendingPathComponent($0) }
        }
    }
    public func isInApplications(_ url: URL) -> Bool { applications.contains(Self.plain(url).deletingLastPathComponent()) }

    private func isInDownloads(_ url: URL) -> Bool { Self.plain(url).deletingLastPathComponent() == downloads }

    /// The Astro at this place, if it really is one. Not in the Trash, on another disk or in a backup, and no link to somewhere else.
    public func read(_ url: URL) -> Copy? {
        let url = URL(fileURLWithPath: url.path), parts = url.pathComponents
        guard url.pathExtension == "app", !parts.contains(where: { [".Trash", ".Trashes", "AppTranslocation"].contains($0) }), parts.dropFirst().first != "Volumes",
              // Not a part of another app.
              !parts.dropLast().contains(where: { $0.hasSuffix(".app") }),
              (try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])).map({ $0.isSymbolicLink == false && $0.isDirectory == true }) == true,
              let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == Self.id, info["CFBundleExecutable"] as? String == "Astro",
              let version = (info["CFBundleShortVersionString"] as? String).flatMap(Version.init), check(url) else { return nil }
        return Copy(url: Self.plain(url), version: version)
    }

    /// Signed as Astro and not changed since, and not by a company with an app of the same name.
    public static let isSigned: @Sendable (URL) -> Bool = { url in
        var code: SecStaticCode?, rule: SecRequirement?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(id)\"" as CFString, [], &rule) == errSecSuccess,
              SecStaticCodeCheckValidity(code, [], rule) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return false }
        guard let team = (info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String else { return true }
        return team == ownTeam
    }
    private static let ownTeam: String? = {
        var me: SecCode?, code: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        return (info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String
    }()

    /// Nothing happens unless this Astro is the newest of all.
    public func plan(for me: Copy, among urls: [URL]) -> Plan {
        var found: [Copy] = []
        guard isInApplications(me.url) || isInDownloads(me.url) else { return Plan() }
        // Asked first by name only: macOS may ask the user before it lets Astro read in some folders.
        let near = urls.filter { !$0.lastPathComponent.hasPrefix(".") && (isInApplications($0) || isInDownloads($0)) }
        for c in near.compactMap(read) where c.url != me.url && !found.contains(where: { $0.url == c.url }) { found.append(c) }
        guard !found.contains(where: { $0.version > me.version }) else { return Plan() }
        let older = found.filter { $0.version < me.version }
        let isHome = isInApplications(me.url) || found.contains { $0.version == me.version && isInApplications($0.url) }
        let places = applications.flatMap { a in older.filter { $0.url.deletingLastPathComponent() == a } }
        return Plan(older: older, place: isHome ? nil : places.first { $0.url.lastPathComponent == "Astro.app" } ?? places.first)
    }

    /// The new one is complete next to its place before anything else happens, and the old one comes back if the last step fails.
    public func carryOut(_ plan: Plan, for me: Copy) -> Result {
        var r = Result()
        if let old = plan.place {
            if let home = try? take(old, me) {
                r.replaced.append(old)
                r.movedTo = home
            } else if read(old.url) == old { r.stayed.append(old) }
        }
        for old in plan.older where old != plan.place {
            if (try? remove(old)) != nil { r.replaced.append(old) } else if read(old.url) == old { r.stayed.append(old) }
        }
        return r
    }

    /// Astro's own copy that nobody needs any more, after it runs from its new place.
    public func leave(_ me: Copy, for new: URL) {
        guard Self.plain(new) != me.url, read(new)?.version == me.version else { return }
        try? remove(me)
    }

    /// What is left when a Mac went off while Astro took a place. Only Astro gives such names.
    public func clearLeftovers() {
        for folder in applications {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(Self.mark) && name.hasSuffix(".app") && UUID(uuidString: String(name.dropFirst(Self.mark.count).dropLast(4))) != nil {
                let url = folder.appendingPathComponent(name)
                guard let made = (try? url.resourceValues(forKeys: [.attributeModificationDateKey]))?.attributeModificationDate, made < Date().addingTimeInterval(-3600) else { continue }
                _ = try? trash(url)
            }
        }
    }

    private struct Failed: Error {}
    private static let mark = ".Astro-"

    /// Gives the old copy a name with its version, and only then looks at what it is. So what goes to the Trash is always what was looked at.
    private func setAside(_ old: Copy) throws -> URL {
        let files = FileManager.default, folder = old.url.deletingLastPathComponent()
        var aside = folder.appendingPathComponent("Astro \(old.version).app")
        if files.fileExists(atPath: aside.path) { aside = folder.appendingPathComponent("Astro \(old.version) \(UUID().uuidString.prefix(8)).app") }
        try files.moveItem(at: old.url, to: aside)
        guard read(aside)?.version == old.version else {
            try files.moveItem(at: aside, to: old.url)
            throw Failed()
        }
        return aside
    }

    private func remove(_ old: Copy) throws {
        let aside = try setAside(old)
        do { _ = try trash(aside) } catch {
            try? FileManager.default.moveItem(at: aside, to: old.url)
            throw error
        }
    }

    /// Gives back where the new one is: "Astro.app", unless something else has that name.
    private func take(_ old: Copy, _ me: Copy) throws -> URL {
        let files = FileManager.default, usual = old.url.deletingLastPathComponent().appendingPathComponent("Astro.app")
        let home = files.fileExists(atPath: usual.path) ? old.url : usual
        let fresh = old.url.deletingLastPathComponent().appendingPathComponent("\(Self.mark)\(UUID().uuidString).app")
        do {
            try files.copyItem(at: me.url, to: fresh)
            guard read(fresh)?.version == me.version else { throw Failed() }
            let aside = try setAside(old)
            do {
                try files.moveItem(at: fresh, to: home)
                do { _ = try trash(aside) } catch {
                    // Without the Trash everything goes back to how it was.
                    try files.moveItem(at: home, to: fresh)
                    throw error
                }
            } catch {
                if !files.fileExists(atPath: old.url.path) { try? files.moveItem(at: aside, to: old.url) }
                throw error
            }
            return home
        } catch {
            try? files.removeItem(at: fresh)
            throw error
        }
    }
}

extension OldCopies.Version { public static func list(_ all: [OldCopies.Copy]) -> String { Set(all.map(\.version.description)).sorted().joined(separator: ", ") } }
