import Foundation

/// What Astro found out about one AI at one address. It is learned once, so no question is paid for twice.
public struct Capabilities: Codable, Equatable, Sendable {
    /// The formats Astro speaks.
    public enum Format: String, Codable, CaseIterable, Sendable {
        case openAIChat, openAIResponses, claude, gemini

        var speaker: any AIFormat {
            switch self {
            case .openAIChat: return OpenAIChatFormat()
            case .openAIResponses: return OpenAIResponsesFormat()
            case .claude: return ClaudeFormat()
            case .gemini: return GeminiFormat()
            }
        }
    }
    public var format: Format
    /// The address that answered, when it is not quite the one the user entered, such as with "/v1" added.
    public var base: String?
    /// Nil until it is known.
    public var pictures: Bool?
    public var thinking: ThinkingSetting
    public var streams: Bool
    /// Whether the service's own computer use works. Nil until it is known.
    public var native: Bool?
    /// The way that was right and quicker. Nil means Astro's own lines.
    public var drive: DriveMode?
    /// The way the last test found best. It stays when the user picks the other one, so "automatic" can go back to it.
    public var best: DriveMode?
    /// Seconds to the first step in each way.
    public var linesSeconds: Double?
    public var nativeSeconds: Double?

    public init(format: Format, base: String? = nil, pictures: Bool? = nil, thinking: ThinkingSetting = .effort, streams: Bool = true,
                native: Bool? = nil, drive: DriveMode? = nil, best: DriveMode? = nil, linesSeconds: Double? = nil, nativeSeconds: Double? = nil) {
        self.format = format
        self.base = base
        self.pictures = pictures
        self.thinking = thinking
        self.streams = streams
        self.native = native
        self.drive = drive
        self.best = best
        self.linesSeconds = linesSeconds
        self.nativeSeconds = nativeSeconds
    }
}

/// Remembers what each AI can do, by address and model. Keys never come here.
public final class CapabilityStore: @unchecked Sendable {
    public static let shared = CapabilityStore(UserDefaults.standard)
    private static let name = "aiCapabilities"
    private let lock = NSLock()
    private let defaults: UserDefaults?
    private var known: [String: Capabilities] = [:]

    /// Without `defaults`, everything is forgotten with the store itself.
    public init(_ defaults: UserDefaults?) {
        self.defaults = defaults
        if let d = defaults?.data(forKey: Self.name), let k = try? JSONDecoder().decode([String: Capabilities].self, from: d) { known = k }
    }

    public func get(address: String, model: String) -> Capabilities? {
        lock.withLock { known[Self.id(address, model)] }
    }

    public func remember(_ c: Capabilities, address: String, model: String) {
        lock.withLock {
            let id = Self.id(address, model)
            guard known[id] != c else { return }
            known[id] = c
            save()
        }
    }

    /// Without a model, everything about the address is forgotten.
    public func forget(address: String, model: String? = nil) {
        lock.withLock {
            if let model { known[Self.id(address, model)] = nil } else {
                let start = Self.id(address, "")
                known = known.filter { !$0.key.hasPrefix(start) }
            }
            save()
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(known) { defaults?.set(d, forKey: Self.name) }
    }

    /// Some people paste a key into the address, so only the parts that can't hold one are used.
    private static func id(_ address: String, _ model: String) -> String {
        var place = "?"
        if var c = URLComponents(string: address) {
            (c.user, c.password, c.query, c.fragment) = (nil, nil, nil, nil)
            place = c.string ?? "?"
        }
        while place.hasSuffix("/") { place.removeLast() }
        return place + "\n" + model
    }
}
