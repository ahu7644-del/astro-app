import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    #if PRACTICE
    private let astro = Controller(Practice.parts)
    #else
    private let astro = Controller()
    #endif
    private var panel: PanelWindow?
    private var bubbles: BubbleWindows?
    private var status: NSStatusItem?
    private var window: NSWindow?
    private var hotKey: HotKey?
    private var companion: Companion?
    private var watching: Set<AnyCancellable> = []
    #if PRACTICE
    private var practice: Practice?
    #endif

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = Self.menuBar()
        #if PRACTICE
        start()
        #else
        Task {
            guard await Renewal.begin() else { return NSApp.terminate(nil) }
            start()
            await Renewal.finish(astro)
        }
        #endif
    }

    private func start() {
        let panel = PanelWindow(astro: astro)
        self.panel = panel
        astro.releaseKeyboard = { [weak panel] in panel?.giveBackKeyboard() }
        astro.hideBar = { [weak panel] in panel?.disappear() }
        let bubbles = BubbleWindows(astro: astro, bar: { [weak panel] in panel?.bar ?? .zero }, barWindow: { [weak panel] in panel?.isVisible == true ? panel : nil })
        self.bubbles = bubbles
        bubbles.warmUp()
        astro.showBubbles = { [weak bubbles] in bubbles?.show($0) }
        astro.keepClear = { [weak bubbles] in bubbles?.keepClear($0, $1) }
        astro.stepAside = { [weak self, weak panel, weak bubbles] away in
            panel?.stepAside(away)
            bubbles?.stepAside(away)
            self?.window?.ignoresMouseEvents = away
        }
        astro.openWindow = { [weak self] in self?.showWindow() }
        panel.appear()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: "Astro")
        item.button?.image = image
        let menu = NSMenu()
        for (title, action, key) in [("Open Astro…", #selector(showWindow), ","), ("Show or Hide the Bar", #selector(togglePanel), ""),
                                     ("Show Last Answer", #selector(showLastAnswer), ""),
                                     ("Pause or Resume Astro", #selector(togglePause), "p"),
                                     ("Quit Astro", #selector(quit), "q")] {
            let m = NSMenuItem(title: title, action: action, keyEquivalent: key)
            m.target = self
            menu.addItem(m)
        }
        item.menu = menu
        status = item

        // Hold Control-Option-Space and talk. Let go to finish the request.
        #if !PRACTICE
        hotKey = HotKey(pressed: { [weak self] in
            self?.panel?.appear()
            self?.astro.hold()
        }, released: { [weak self] in self?.astro.letGo() })
        if hotKey == nil { astro.show(problem: "Another app uses ⌃⌥Space", help: "Click the microphone in the bar to talk, or change that app’s shortcut and open Astro again.") }
        #endif
        #if PRACTICE
        practice = Practice(astro)
        #else
        let companion = Companion()
        self.companion = companion
        Pointer.companion = companion
        astro.$phase.combineLatest(astro.$paused, astro.$showsCompanion).sink { [weak companion] phase, paused, shows in
            MainActor.assumeIsolated {
                companion?.isActive = phase == .listening || phase == .working
                companion?.isOn = shows && !paused
            }
        }.store(in: &watching)
        astro.watchUserInput()
        astro.warmUp()
        showWindow()
        #endif
    }

    @objc private func showLastAnswer() { astro.showLastAnswer() }

    @objc private func togglePause() {
        astro.paused.toggle()
        panel?.appear()
    }

    @objc private func togglePanel() {
        guard let panel else { return }
        panel.isVisible ? panel.disappear() : panel.appear()
    }

    /// The usual menus, so that ⌘Q quits, ⌘W closes the window and ⌘V pastes a key.
    private static func menuBar() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
        }
        add("Astro", [("Hide Astro", #selector(NSApplication.hide(_:)), "h"), ("Quit Astro", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return bar
    }

    func applicationWillTerminate(_ notification: Notification) { astro.quit() }

    /// While its window is open, Astro is in the Dock like any app.
    @objc private func showWindow() {
        // Not before older copies are dealt with.
        guard panel != nil else { return }
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: AstroWindow(astro: astro)))
            w.title = "Astro"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 760, height: 580))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel?.appear()
        showWindow()
        return false
    }

    @objc private func quit() {
        astro.stop()
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }
}
