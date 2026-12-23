#if PRACTICE
import AppKit
import AstroCore
import ScreenCaptureKit
import SwiftUI

/// The practice build: a window of its own to try things in. It is never released.
/// `ASTRO_PRACTICE=1 ./scripts/build-app.sh` makes it. `ASTRO_PICTURES=<folder>` takes pictures of every bubble and quits.
@MainActor
final class Practice {
    private static weak var window: NSWindow?
    /// Hands work only while this is true.
    static var isInFront: Bool { NSApp?.isActive == true && window != nil && NSApp.keyWindow === window }
    /// Counted from the top left corner.
    static var frame: CGRect? {
        guard let f = window?.frame, let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
    }

    /// Nothing of the real Astro is used: no logs, no settings, no AI.
    static var parts: Parts {
        let id = "astro-practice"
        UserDefaults.standard.removePersistentDomain(forName: id)
        return Parts(store: UserDefaults(suiteName: id)!, logs: RunStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(id)), brain: Silent())
    }
    private struct Silent: Brain {
        func answer(_ q: BrainRequest) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream { $0.yield(#"{"do":"done","text":"This is the practice build."}"#); $0.finish() } }
    }

    private let window: NSWindow

    init(_ astro: Controller) {
        window = NSWindow(contentRect: NSRect(x: 40, y: 120, width: 960, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Practice"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Stage())
        Self.window = window
        if let folder = ProcessInfo.processInfo.environment["ASTRO_PICTURES"] {
            // It stays in the back of the user's work and takes no focus.
            window.level = .floating
            window.orderFrontRegardless()
            Task { await takePictures(astro, URL(fileURLWithPath: folder)); exit(0) }
        } else { window.makeKeyAndOrderFront(nil) }
    }

    /// Light, dark and busy parts, to see whether text stays easy to read over all of them.
    private struct Stage: View {
        var body: some View {
            HStack(spacing: 0) {
                Color.white.overlay { Text(String(repeating: "Black words on a white page. ", count: 60)).foregroundStyle(.black).padding() }
                Color.black.overlay { Text(String(repeating: "White words on a black page. ", count: 60)).foregroundStyle(.white).padding() }
                LinearGradient(colors: [.yellow, .red, .blue, .green], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }

    private func takePictures(_ astro: Controller, _ folder: URL) async {
        let four = [Card(title: "Tram 4", text: "Leaves every 8 minutes, 21 minutes in all."), Card(title: "Bus 12", text: "Leaves at 14:05 and 14:35. You walk 6 minutes at the end."),
                    Card(title: "Bike", text: "18 minutes, mostly along the river."), Card(title: "On foot", text: "52 minutes.")]
        let long = (1...14).map { "Point \($0). The contract runs for a year, and you can end it a month before that." }.joined(separator: "\n")
        let wide = NSRect(x: 0, y: 0, width: NSScreen.main!.frame.width, height: NSScreen.main!.frame.height)
        let small = window.frame
        var things: [NSView] = []
        for look in [BubbleStyle.Look.light, .dark] {
            astro.style.look = look
            NSApp.appearance = look.appearance
            func shot(_ name: String, full: Bool = false, size: BubbleStyle.Size = .normal, after: Double = 3.5, leaves: Bool = false, _ show: () -> Void) async {
                window.setFrame(full ? wide : small, display: true)
                astro.style.size = size
                show()
                try? await Task.sleep(for: .seconds(after))
                await picture(folder.appendingPathComponent("\(look.rawValue)-\(name).png"))
                astro.clearBoard()
                if leaves {
                    try? await Task.sleep(for: .seconds(0.05))
                    await picture(folder.appendingPathComponent("\(look.rawValue)-\(name)-leaves.png"))
                }
                things.forEach { $0.removeFromSuperview() }
                things = []
                try? await Task.sleep(for: .seconds(0.4))
            }
            await shot("short") { astro.practice { $0.begin(); $0.answer([Card(text: "It rains from 3 pm, so take an umbrella.")], whole: true) } }
            await shot("cards") { astro.practice { $0.begin(); $0.answer(four, whole: true) } }
            await shot("cards-over-page", full: true) { astro.practice { $0.begin(); $0.answer(four, whole: true) } }
            await shot("cards-huge", size: .huge) { astro.practice { $0.begin(); $0.answer(four, whole: true) } }
            await shot("long") { astro.practice { $0.begin(); $0.answer([Card(title: "What the contract says", text: long)], whole: true) } }
            await shot("arriving") { astro.practice { $0.begin(); $0.answer([four[0], Card(title: "Bus 12", text: "Leaves at 14:05 and")], whole: false) } }
            await shot("near") { astro.practice { $0.begin(); $0.answer([Card(text: "This one is the cheapest.", frame: CGRect(x: 200, y: 400, width: 90, height: 24))], whole: true) } }
            let busy = [CGRect(x: 40, y: 152, width: 200, height: 600), CGRect(x: 60, y: 200, width: 160, height: 24), CGRect(x: 60, y: 420, width: 160, height: 24), CGRect(x: 60, y: 640, width: 160, height: 24)]
            // The thing itself is on the page too, to see whether the note and the drawing fit it.
            func about(_ title: String, _ text: String, _ thing: CGRect, name: String = "Settings", circle: Bool = false) -> Card {
                let l = NSTextField(labelWithString: name), top = NSScreen.screens[0].frame.maxY
                (l.wantsLayer, l.textColor, l.alignment) = (true, .black, .center)
                l.layer?.backgroundColor = CGColor(gray: 0.88, alpha: 1)
                l.layer?.cornerRadius = 6
                guard let page = window.contentView else { return Card() }
                l.frame = page.convert(window.convertFromScreen(NSRect(x: thing.minX, y: top - thing.maxY, width: thing.width, height: thing.height)), from: nil)
                page.addSubview(l)
                things.append(l)
                var c = Card(title: title, text: text, frame: thing, circle: circle)
                c.busy = busy
                return c
            }
            await shot("arrows", full: true, leaves: true) { astro.practice { $0.begin(); $0.answer([about("", "1  Start a new task", busy[1], name: "New chat"), about("", "2  Pick a project", busy[2], name: "Projects"), about("", "3  Reopen a chat", busy[3], name: "Recent")], whole: true) } }
            await shot("ring", full: true, leaves: true) { astro.practice { $0.begin(); $0.answer([about("Click here", "It opens the settings for this page.", CGRect(x: 700, y: 420, width: 90, height: 28), circle: true)], whole: true) } }
            await shot("ring-wide", full: true) { astro.practice { $0.begin(); $0.answer([about("", "This comment looks like spam.", CGRect(x: 100, y: 300, width: 680, height: 58), name: "Claim your free tokens now, only 27 spots left", circle: true)], whole: true) } }
            for i in 0..<14 { await shot(String(format: "ring-%02d", i), full: true, after: 0.03 + 0.07 * Double(i)) { astro.practice { $0.begin(); $0.answer([about("Click here", "It opens the settings.", CGRect(x: 700, y: 420, width: 90, height: 28), circle: true)], whole: true) } } }
            await shot("question", full: true) { astro.practice { $0.ask("Press “Send” in Mail, to Sam") } }
            await shot("question-at-control", full: true) { astro.practice { $0.ask("Press “Send” in Mail, to Sam", near: CGRect(x: 700, y: 420, width: 70, height: 28)) } }
            await shot("question-long", full: true) { astro.practice { $0.ask("Type “Hi Sam, I will be there at six and bring the cake, the plates and the candles” into “Message” in Messages, to Sam and four other people") } }
            await shot("progress", full: true) { astro.practice { $0.progress("Press “New Message” in Mail") } }
            await shot("problem", full: true) { astro.show(problem: "The AI did not answer", help: "Look at the connection in Astro, then ask me again.", offer: .settings) }
            await shot("everything", full: true) {
                astro.practice { $0.begin(); $0.answer([four[0], four[1]], whole: true); $0.progress("Press “New Message” in Mail"); $0.ask("Press “Send” in Mail, to Sam") }
            }
            await shot("tools") { astro.practice { $0.begin(); $0.answer([four[0], four[1]], whole: true); $0.pin($0.bubbles[0].id) };
                // As if the mouse was over the first one.
                Task { for _ in 0..<90 { for case let w as BubbleWindow in NSApp.windows where w.model.bubble.title == "Tram 4" { w.model.over(true) }; try? await Task.sleep(for: .milliseconds(40)) } }
            }
        }
    }

    /// Only windows of this program are in the picture.
    private func picture(_ url: URL) async {
        guard let c = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let display = c.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { return print("no permission for pictures") }
        let s = SCStreamConfiguration()
        (s.width, s.height, s.showsCursor) = (display.width * 2, display.height * 2, false)
        s.scalesToFit = true
        let filter = SCContentFilter(display: display, including: c.applications.filter { $0.processID == getpid() }, exceptingWindows: [])
        guard let i = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: s) else { return print("no picture") }
        try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: url)
    }
}

extension Controller {
    func practice(_ change: (inout Board) -> Void) { change(&board) }
    func clearBoard() { board = Board() }
}
#endif
