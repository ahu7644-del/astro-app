import AppKit
import SwiftUI

/// The bar at the top middle of the screen. It never takes focus from the
/// app the user is in, except while they type into it.
@MainActor
final class PanelWindow: NSPanel {
    static let area = NSSize(width: 520, height: 96)

    init(astro: Controller) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.area), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = FirstClickHost(rootView: PanelView(astro: astro))
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    /// The part of the window the user sees, counted from the top left corner of the main display.
    var bar: CGRect {
        let v = ((isVisible ? screen : nil) ?? NSScreen.main)?.visibleFrame ?? .zero, top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: v.midX - 240, y: top - v.maxY + 10, width: 480, height: 56)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func place() {
        guard let screen = isVisible ? (self.screen ?? NSScreen.main) : NSScreen.main else { return }
        let v = screen.visibleFrame  // below the menu bar and the notch
        setFrame(NSRect(x: v.midX - Self.area.width / 2, y: v.maxY - Self.area.height, width: Self.area.width, height: Self.area.height), display: true)
    }

    func appear() {
        guard !isVisible else { return }
        place()
        let end = frame
        alphaValue = 0
        if !Look.calm { setFrame(end.offsetBy(dx: 0, dy: 18), display: false) }
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.4
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            animator().alphaValue = 1
            animator().setFrame(end, display: true)
        }
    }

    func disappear() {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.2
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in MainActor.assumeIsolated { self?.orderOut(nil) } })
    }

    /// Out of the way of a click, and back again.
    func stepAside(_ away: Bool) {
        ignoresMouseEvents = away
        NSAnimationContext.runAnimationGroup { c in
            c.duration = away ? 0.05 : 0.25
            animator().alphaValue = away ? 0.15 : 1
        }
    }

    /// Keys go to the app behind again, so Astro never types into itself.
    func giveBackKeyboard() {
        guard isKeyWindow else { return }
        makeFirstResponder(nil)
        orderOut(nil)
        orderFrontRegardless()
    }
}

/// The first click works, even though Astro is never the active app.
private final class FirstClickHost: NSHostingView<PanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PanelView: View {
    @ObservedObject var astro: Controller
    @FocusState private var typing: Bool
    @State private var hovering = false

    /// Shows while the pointer is over the bar.
    @ViewBuilder private var close: some View {
        if hovering {
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20).astroGlass(Circle(), interactive: true)
                    .contentShape(Circle())
            }
            .buttonStyle(Springy())
            .help("Quit Astro")
            .accessibilityLabel("Quit Astro")
            .offset(x: -3, y: -5)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { astro.openWindow() } label: { Badge(phase: astro.phase, level: astro.level) }
                    .buttonStyle(Springy())
                    .help("Open Astro")
                    .accessibilityLabel("Open Astro")
                middle.frame(maxWidth: .infinity, alignment: .leading)
                if astro.hasFullAccess {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .help("Full access is on: Astro does not ask before it acts")
                        .accessibilityLabel("Full access is on")
                }
                controls
            }
            .padding(.leading, 9)
            .padding(.trailing, 8)
            .frame(width: astro.phase == .resting ? 400 : 480, height: 56)
            .astroGlass(Capsule())
            .overlay(alignment: .topLeading) { close }
            .onHover { inside in withAnimation(Look.motion) { hovering = inside } }
            .contextMenu {
                Button("Open Astro") { astro.openWindow() }
                Button(astro.paused ? "Resume Astro" : "Pause Astro") { astro.paused.toggle() }
                Button("Show Last Answer") { astro.showLastAnswer() }.disabled(!astro.hasLastAnswer)
                Button("Hide the Bar") { astro.stop(); astro.hideBar() }
                Divider()
                Button("Quit Astro") { NSApp.terminate(nil) }
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .frame(width: PanelWindow.area.width, height: PanelWindow.area.height)
        .animation(Look.motion, value: astro.phase)
    }

    /// Only the state and the text field. What Astro says is in its bubbles.
    @ViewBuilder private var middle: some View {
        HStack(spacing: 10) {
            if astro.phase == .working { ProgressView().controlSize(.small).transition(.opacity).accessibilityHidden(true) }
            if let status {
                Text(status).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                    .id(status)
                    .transition(Look.calm ? .opacity : AnyTransition(.blurReplace))
            }
            if !astro.paused, astro.phase == .resting || astro.phase == .working {
                TextField("What should Astro do?", text: $astro.typed, prompt: Text(astro.phase == .working ? "Add something" : "Talk or type"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
                    .focused($typing)
                    .onSubmit { typing = false; astro.submitTyped() }
                    .accessibilityLabel("What should Astro do?")
            }
        }
    }

    private var status: String? {
        if astro.paused { return "Paused" }
        switch astro.phase {
        case .resting: return nil
        case .listening: return "Listening"
        case .working: return "Working"
        case .asking: return "Waiting for your answer"
        case .held: return "Paused while you use your Mac"
        case .finished: return "Done"
        case .problem: return "That did not work"
        }
    }

    @ViewBuilder private var controls: some View {
        if astro.paused {
            RoundButton(symbol: "play.fill", label: "Resume Astro") { astro.paused = false }
        } else { active }
    }

    @ViewBuilder private var active: some View {
        switch astro.phase {
        case .held:
            Button("Continue") { astro.goOn() }.buttonStyle(PillButton(strong: true)).transition(.scale(scale: 0.85).combined(with: .opacity))
            RoundButton(symbol: "stop.fill", label: "Stop") { astro.stop() }
        case .resting:
            Button { astro.openWindow() } label: {
                HStack(spacing: 5) {
                    ConnectionDot(connection: astro.connection)
                    Text(astro.isReady ? astro.provider.shortName : "Connect an AI").font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
                }
            }
            .buttonStyle(Springy())
            .foregroundStyle(.secondary)
            .help("Requests go to " + astro.destination)
            RoundButton(symbol: "pause.fill", label: "Pause Astro") { astro.paused = true }
            microphone
        default:
            if astro.micOpen { Wave(level: astro.level) } else if astro.phase != .listening { microphone }
            if astro.micOpen || astro.working { RoundButton(symbol: "stop.fill", label: "Stop") { astro.stop() } }
        }
    }

    private var microphone: some View {
        RoundButton(symbol: "mic.fill", label: "Keep listening, or hold ⌃⌥Space to talk") { astro.toggleMicrophone() }
    }
}

/// The eclipse. It swells a little with the voice.
private struct Badge: View {
    let phase: Controller.Phase
    let level: Double

    var body: some View {
        Image(nsImage: Look.logo)
            .resizable().scaledToFit()
            .frame(width: 38, height: 38)
            .clipShape(Circle())
            .scaleEffect(Look.calm ? 1 : 1 + 0.06 * level)
            .animation(.easeOut(duration: 0.12), value: level)
            .overlay(alignment: .bottomTrailing) { mark }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var mark: some View {
        if phase == .finished || phase == .problem {
            Image(systemName: phase == .finished ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, phase == .finished ? .green : .orange)
                .font(.system(size: 15, weight: .bold))
                .transition(.scale.combined(with: .opacity))
        }
    }
}

private struct Wave: View {
    let level: Double
    private let shape = [0.45, 0.8, 0.6, 1.0, 0.5]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(shape.indices, id: \.self) { i in
                Capsule()
                    .fill(.primary)
                    .frame(width: 3, height: 5 + 21 * level * shape[i])
            }
        }
        .frame(width: 30, height: 28)
        .animation(Look.calm ? nil : .spring(duration: 0.18, bounce: 0.3), value: level)
        .accessibilityHidden(true)
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isOver = false

    init(symbol: String, label: String, action: @escaping () -> Void) { (self.symbol, self.label, self.action) = (symbol, label, action) }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(Circle().fill(.primary.opacity(isOver ? 0.14 : 0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(Springy())
        .onHover { isOver = $0 }
        .help(label)
        .accessibilityLabel(label)
        .transition(Look.calm ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
    }
}

struct Springy: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Look.motion, value: configuration.isPressed)
    }
}

struct PillButton: ButtonStyle {
    let strong: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .fixedSize()
            .padding(.horizontal, 13)
            .frame(height: 28)
            .foregroundStyle(strong ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(Capsule().fill(strong ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.09))))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(Look.motion, value: configuration.isPressed)
    }
}
