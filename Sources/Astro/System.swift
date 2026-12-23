import AVFoundation
import AppKit
import ApplicationServices
import AstroCore
import Carbon.HIToolbox
import Security
import Speech

/// A shortcut that works in every app: ⌃⌥Space, held to talk.
@MainActor
final class HotKey {
    private let pressed: () -> Void
    private let released: () -> Void
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init?(pressed: @escaping () -> Void, released: @escaping () -> Void) {
        self.pressed = pressed
        self.released = released
        var kinds = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            guard let event, let me else { return noErr }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated {
                let hotKey = Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue()
                down ? hotKey.pressed() : hotKey.released()
            }
            return noErr
        }, 2, &kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr else { return nil }
        let id = EventHotKeyID(signature: 0x4153_5452, id: 1)  // "ASTR"
        guard RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &key) == noErr else {
            if let handler { RemoveEventHandler(handler) }
            return nil
        }
    }
}

/// API keys live in the Mac's Keychain, never in a file.
enum Keychain {
    private static func query(_ id: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "Astro AI key", kSecAttrAccount: id]
    }

    static func read(_ id: String) -> String? {
        var q = query(id)
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult static func save(_ key: String, for id: String) -> Bool {
        SecItemDelete(query(id) as CFDictionary)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return true }
        var q = query(id)
        q[kSecValueData] = Data(k.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

enum Permissions {
    static var canControl: Bool { AXIsProcessTrusted() }
    static var canSee: Bool { CGPreflightScreenCaptureAccess() }
    static var canHear: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized && SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    static func askForControl() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
    static func askToSee() { if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") } }

    static func askToHear() async {
        let speech = await requestSpeech()
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        if !microphone { await MainActor.run { open("Privacy_Microphone") } } else if !speech { await MainActor.run { open("Privacy_SpeechRecognition") } }
    }

    private static func requestSpeech() async -> Bool {
        await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    }

    static func open(_ pane: String) {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) { NSWorkspace.shared.open(u) }
    }
}

/// The apps installed on this Mac.
@MainActor
final class AppFinder {
    static let shared = AppFinder()
    private var places: [String: URL] = [:]
    var names: [String] { places.keys.sorted() }

    private init() { refresh() }

    func refresh() {
        let files = FileManager.default
        let folders = ["/System/Applications", "/System/Applications/Utilities", "/Applications", "/Applications/Utilities",
                       files.homeDirectoryForCurrentUser.path + "/Applications", "/System/Library/CoreServices/Applications"]
        var found: [String: URL] = ["Finder": URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for folder in folders {
            for item in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where item.hasSuffix(".app") {
                found[String(item.dropLast(4))] = URL(fileURLWithPath: folder + "/" + item)
            }
        }
        // Safari lives outside the usual folders on recent systems.
        if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") { found["Safari"] = safari }
        places = found
    }

    func find(_ said: String) -> URL? {
        AppNames.find(said, in: names, loosely: true).flatMap { places[$0] }
    }
}
