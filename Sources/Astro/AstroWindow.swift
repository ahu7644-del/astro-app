import AstroCore
import SwiftUI

/// Astro's own window: what it is connected to, what it may do, and what it did.
struct AstroWindow: View {
    enum Page: String, CaseIterable, Identifiable {
        case connection = "Connection", bubbles = "Appearance", permissions = "Permissions", activity = "Activity"
        var id: String { rawValue }
        var symbol: String { self == .connection ? "link" : self == .bubbles ? "paintbrush" : self == .permissions ? "lock.shield" : "list.bullet" }
    }

    @ObservedObject var astro: Controller
    @State private var page: Page? = .connection

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                .navigationSplitViewColumnWidth(170)
                .safeAreaInset(edge: .top) {
                    HStack(spacing: 10) {
                        Image(nsImage: Look.logo).resizable().scaledToFit().frame(width: 34, height: 34).clipShape(Circle())
                        Text("Astro").font(.title3.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .safeAreaInset(edge: .bottom) {
                    Button { NSApp.terminate(nil) } label: { Label("Quit Astro", systemImage: "power").frame(maxWidth: .infinity) }
                        .controlSize(.large)
                        .padding(12)
                }
        } detail: {
            switch page ?? .connection {
            case .connection: ConnectionPage(astro: astro)
            case .bubbles: BubblesPage(astro: astro)
            case .permissions: PermissionsPage(astro: astro)
            case .activity: ActivityPage(astro: astro)
            }
        }
        .frame(minWidth: 700, minHeight: 520)
    }
}

private struct BubblesPage: View {
    @ObservedObject var astro: Controller

    var body: some View {
        Form {
            Section {
                Picker("Text size", selection: $astro.style.size) { ForEach(BubbleStyle.Size.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    .pickerStyle(.segmented)
                Picker("Color", selection: $astro.style.look) { ForEach(BubbleStyle.Look.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    .pickerStyle(.segmented)
                Toggle("Show what Astro is doing, in one line under the bar", isOn: $astro.style.showsProgress)
                Toggle("Show Astro’s pointer next to yours", isOn: $astro.showsCompanion)
                Button("Show an example") { astro.showExample() }
            } footer: { Text("Astro answers in bubbles next to the window you are in. Hold the mouse over one to keep it, copy it or pin it. Say “make the text bigger” while an answer is on the screen, or “make your text bigger” at any time. Answers are never saved.") }
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
    }
}

/// Green when the last answer worked, orange when it did not.
struct ConnectionDot: View {
    let connection: Controller.Connection
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }
    private var color: Color {
        switch connection {
        case .good: .green
        case .bad: .orange
        case .testing: .yellow
        case .unknown: .gray
        }
    }
}

private struct PermissionsPage: View {
    @ObservedObject var astro: Controller
    @State private var allowed = [false, false, false]
    @State private var entry = ""
    @State private var warns = false

    private func add() {
        let e = entry.trimmingCharacters(in: .whitespaces)
        if !e.isEmpty, !astro.neverLook.contains(e) { astro.neverLook.append(e) }
        entry = ""
    }

    var body: some View {
        Form {
            Section("Allow on this Mac") {
                row(0, "Accessibility", "To read buttons, press them and type") { Permissions.askForControl() }
                row(1, "Screen Recording", "To see the app in front") { Permissions.askToSee() }
                row(2, "Microphone and Speech", "To hear you. Speech is understood on this Mac") { Task { await Permissions.askToHear() } }
            }
            Section {
                Picker("Astro asks", selection: Binding(get: { astro.asking }, set: { if $0 == .never { warns = true } else { astro.asking = $0 } })) {
                    Text("Before risky steps").tag(Controller.Asking.usually)
                    Text("Less often (auto mode)").tag(Controller.Asking.less)
                }
                if astro.hasFullAccess {
                    Label("Full access is on. Astro sends, buys, deletes and runs commands on your order without asking again.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            } header: { Text("Questions") } footer: { Text("In auto mode Astro asks less: it presses buttons without a name, types in Terminal and opens pages you did not name. It still asks before it sends, buys, deletes or shares, before Return runs something in Terminal, and when it can’t tell. In every mode it leaves passwords and everything under “Never look at” alone, and Esc twice stops it.") }
            .alert("Turn on full access?", isPresented: $warns) {
                Button("Turn on", role: .destructive) { astro.asking = .never }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This is the most dangerous mode. Astro will send messages, buy, delete, share and run Terminal commands without asking you. If it mishears you, or a web page or message tricks the AI, you may not be able to undo it. It stays on, also after a restart, until you turn it off here. Press Esc twice to stop Astro.") }
            Section {
                ForEach(astro.neverLook, id: \.self) { entry in
                    LabeledContent(entry) {
                        Button("Remove") { astro.neverLook.removeAll { $0 == entry } }.accessibilityLabel("Remove \(entry)")
                    }
                }
                HStack {
                    TextField("Add an app, a site or words in a window’s name", text: $entry, prompt: Text("Diary, clinic.example")).onSubmit(add)
                    Button("Add", action: add).disabled(entry.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: { Text("Never look at") } footer: { Text("Password managers and many well-known banks are always on this list. Add yours if it is a smaller one, or write !example.com to allow a site. Astro reads nothing there, takes no picture, and does not click or type.") }
            Section("How to use Astro") {
                Label("Hold ⌃⌥Space and talk. Astro starts while you are still talking.", systemImage: "keyboard")
                Label("Or click the microphone in the bar to keep it listening. It closes after 30 quiet seconds.", systemImage: "mic")
                Label("Say “stop”, or press Esc twice, to stop.", systemImage: "stop.circle")
            }
            Section("What leaves this Mac") {
                Text("Your words, and the text and picture of the app in front, go to the AI on the Connection page. While you talk, unfinished sentences go there too. For five minutes your last request goes along in short, so that you can say “now make it bold”.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Permissions")
        .task {
            while !Task.isCancelled {
                allowed = [Permissions.canControl, Permissions.canSee, Permissions.canHear]
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func row(_ i: Int, _ name: String, _ why: String, _ ask: @escaping () -> Void) -> some View {
        LabeledContent {
            if allowed[i] { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button("Allow…", action: ask) }
        } label: {
            Text(name)
            Text(why)
        }
    }
}

private struct ActivityPage: View {
    @ObservedObject var astro: Controller
    @State private var failedOnly = false
    @State private var open: Set<UUID> = []
    @State private var asksToDelete = false

    private var shown: [RunLog] { failedOnly ? astro.runs.filter(\.hasFailure) : astro.runs }

    var body: some View {
        Group {
            if shown.isEmpty {
                ContentUnavailableView(failedOnly ? "No failures" : "Nothing yet", systemImage: failedOnly ? "checkmark.circle" : "sparkles",
                                       description: Text(failedOnly ? "No request of the last \(RunStore.days) days had a problem." : "Each request shows up here with every step it took."))
            } else {
                List(shown) { log in
                    DisclosureGroup(isExpanded: Binding(get: { open.contains(log.id) }, set: { if $0 { open.insert(log.id) } else { open.remove(log.id) } })) {
                        RunDetails(log: log)
                        HStack {
                            Spacer()
                            Button("Copy") { copy([log]) }
                            Button("Export…") { export([log]) }
                            Button("Delete", role: .destructive) { astro.delete([log.id]) }
                        }
                        .controlSize(.small)
                    } label: { RunRow(log: log) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("Kept on this Mac for \(RunStore.days) days, then deleted. It holds what you said and window names. Pictures and what Astro types are left out, and passwords or keys you say are hidden when Astro can tell.")
                .font(.caption).foregroundStyle(.secondary).padding(8).frame(maxWidth: .infinity).background(.bar)
        }
        .navigationTitle("Activity")
        .toolbar {
            Toggle("Failed only", isOn: $failedOnly).toggleStyle(.checkbox)
            Button("Copy") { copy(shown) }.disabled(shown.isEmpty)
            Button("Export…") { export(shown) }.disabled(shown.isEmpty)
            Button("Delete…") { asksToDelete = true }.disabled(shown.isEmpty)
        }
        .confirmationDialog("Delete \(shown.count == 1 ? "this log" : "these \(shown.count) logs")?", isPresented: $asksToDelete) {
            Button("Delete", role: .destructive) { astro.delete(shown.map(\.id)) }
        } message: { Text("This cannot be undone.") }
    }

    private func copy(_ logs: [RunLog]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(logs.map(\.text).joined(separator: "\n\n----\n\n"), forType: .string)
    }

    private func export(_ logs: [RunLog]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Astro log.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try RunStore.export(logs).write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
    }
}

private struct RunRow: View {
    let log: RunLog

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(log.title).lineLimit(1)
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(log.started.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        let state = switch log.end {
        case .working: "Working"
        case .waiting: "Waiting for you"
        case .done: "Done"
        case .failed: "Failed"
        case .stopped: "Stopped"
        }
        return ([state, log.total.map(seconds), log.steps.count == 1 ? "1 step" : "\(log.steps.count) steps", log.end == .done ? nil : log.ending] as [String?])
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var symbol: String {
        switch log.end {
        case .working: "circle.dotted"
        case .waiting: "hand.raised.fill"
        case .done: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .stopped: "stop.circle.fill"
        }
    }
    private var color: Color { log.end == .done ? .green : log.end == .failed ? .orange : .secondary }
}

private func seconds(_ ms: Int) -> String { ms < 1000 ? "\(ms) ms" : String(format: "%.1f s", Double(ms) / 1000) }

private struct RunDetails: View {
    let log: RunLog

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            part("Heard", log.heard.map { ($0.at, $0.text, nil, nil) })
            part("Saw", log.seen.map { ($0.at, ($0.window.isEmpty ? $0.app : "\($0.app), \($0.window)") + ($0.by == "user" ? " (you opened it)" : $0.by == "astro" ? " (Astro opened it)" : ""), nil, nil) })
            part("AI", log.answers.map { ($0.at, [$0.model, $0.picture == false ? "no picture sent" : nil, $0.ended].compactMap { $0 }.joined(separator: " · "), "\($0.firstWords.map { "first words " + seconds($0) + ", " } ?? "")all " + seconds($0.total), $0.problem) })
            part("Steps", log.steps.map { s in
                (s.at, "\(s.what) in \(s.place)", (s.how.isEmpty ? "" : s.how + ", ") + seconds(s.milliseconds),
                 s.result == .worked ? nil : s.problem ?? "It failed.")
            })
            part("Loops noticed", (log.guarded ?? []).map { ($0.at, $0.text, nil, nil) })
            if let missing = log.missing, !missing.isEmpty { part("Permissions not given", [(log.started, missing.joined(separator: ", "), nil, nil)]) }
            if !log.ending.isEmpty { part("Ended", [(log.ended ?? log.started, log.ending, nil, nil)]) }
        }
        .textSelection(.enabled)
        .padding(.vertical, 4)
    }

    @ViewBuilder private func part(_ name: String, _ lines: [(Date, String, String?, String?)]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(lines.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(lines[i].0.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(1)))).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(lines[i].1)
                            if let problem = lines[i].3 { Text(problem).font(.caption).foregroundStyle(.orange) }
                        }
                        Spacer()
                        if let time = lines[i].2 { Text(time).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }
}
