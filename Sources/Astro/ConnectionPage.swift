import AstroCore
import SwiftUI

/// Connects any AI in four steps: pick it, give it a key or an address, pick a model, test it.
struct ConnectionPage: View {
    @ObservedObject var astro: Controller
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [String] = []
    @State private var note = ""
    @State private var loading = false
    @State private var signedIn: Bool?
    @State private var signIn: Task<Void, Never>?

    init(astro: Controller) { _astro = ObservedObject(wrappedValue: astro) }

    private var isPlan: Bool { astro.provider.wire == .codex }
    private var isOwn: Bool { astro.provider.id == "custom" }

    var body: some View {
        Form {
            now
            pickAI
            access
            pickModel
            test
            settings
        }
        .formStyle(.grouped)
        .navigationTitle("Connection")
        .onAppear(perform: refresh)
        .onChange(of: astro.providerID) { key = ""; models = []; note = ""; refresh() }
        // Another address has other models.
        .onChange(of: astro.address) { models = []; note = ""; hasKey = astro.key != nil }
    }

    // MARK: - The parts

    private var now: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                ConnectionDot(connection: astro.connection).padding(.top, 6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(astro.provider.name).font(.headline)
                    Text(status).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            LabeledContent("Requests go to", value: goesTo)
            LabeledContent("Model", value: astro.model.isEmpty ? (isPlan ? "Quickest for Astro" : "None yet") : astro.model)
            LabeledContent("Signs in with", value: signInName)
        }
    }

    private var pickAI: some View {
        Section {
            Picker("AI", selection: $astro.providerID) { ForEach(Provider.all) { Text($0.name).tag($0.id) } }
        } header: { Text("1. Pick an AI") } footer: {
            if isOwn {
                // Verbatim, or the address would become a link.
                Text(verbatim: "This works with any service that has an address in the style of OpenAI or Claude, and with AI apps on this Mac. For LM Studio, start its server and enter http://localhost:1234/v1. Astro finds out the format by itself.")
            }
        }
    }

    private var access: some View {
        Section {
            if isPlan { plan }
            if isOwn { TextField("Address", text: $astro.address, prompt: Text("https://…/v1")) }
            if astro.provider.needsKey || isOwn { keyRow }
            if let page = keyPage { Link("Get a key from \(astro.provider.shortName)", destination: page) }
            if astro.provider.id == "ollama" {
                Text("Install Ollama, open it and download a model there. It needs no key.").foregroundStyle(.secondary)
            }
        } header: { Text("2. " + accessTitle) }
    }

    @ViewBuilder private var plan: some View {
        if CodexBrain.find() == nil {
            Text("Install OpenAI’s Codex first. Astro uses it to sign in with ChatGPT.").foregroundStyle(.orange)
        }
        if let signedIn {
            LabeledContent("ChatGPT account") {
                if signedIn {
                    Button("Sign out") { Task { await astro.signOut(); refresh() } }
                } else if let signIn {
                    HStack {
                        Text("Finish in your browser…").foregroundStyle(.secondary)
                        Button("Cancel") { signIn.cancel() }
                    }
                } else {
                    Button("Sign in with ChatGPT") { startSignIn() }
                }
            }
            Text("This sign-in is Astro’s own. Your Codex settings and instructions are not used, and stay as they are.").foregroundStyle(.secondary)
        }
    }

    private var keyRow: some View {
        HStack {
            SecureField(isOwn ? "API key, if it needs one" : "API key", text: $key, prompt: Text(hasKey ? "Saved in your Keychain" : "Paste your key")).onSubmit(saveKey)
            Button("Save", action: saveKey).disabled(key.isEmpty)
            if hasKey { Button("Remove", action: removeKey) }
        }
    }

    private var pickModel: some View {
        Section {
            HStack {
                TextField("Model", text: $astro.model, prompt: Text(isPlan ? "Quickest for Astro" : "Pick one"))
                if !models.isEmpty { Menu("Choose") { ForEach(models, id: \.self) { m in Button(m) { astro.model = m } } }.fixedSize() }
                Button(loading ? "Loading…" : "Load models", action: loadModels).disabled(loading)
            }
            if let suggestion {
                HStack {
                    Text("Not sure which one?").foregroundStyle(.secondary)
                    Spacer()
                    Button("Use \(suggestion)") { astro.model = suggestion }
                }
            }
            if astro.provider.id == "claude", astro.model == "claude-opus-5-6" {
                Text("Anthropic keeps requests to this model for 30 days.").foregroundStyle(.secondary)
            }
            if !note.isEmpty { Text(note).foregroundStyle(.orange) }
        } header: { Text("3. Pick a model") } footer: {
            if isPlan { Text("You can leave this empty.") }
        }
    }

    private var test: some View {
        Section {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(findings, id: \.self) { Text($0) }
                }
                .foregroundStyle(.secondary)
                Spacer()
                Button("Test") { saveKey(); astro.testConnection() }.disabled(astro.connection == .testing)
            }
            if astro.offersNative {
                Picker("How it controls your Mac", selection: $astro.driveChoice) {
                    ForEach(DriveChoice.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                if let known = astro.known, let why = astro.driveChoice.note(known, sendsPictures: astro.sendsPictures) {
                    Text(why).foregroundStyle(.secondary)
                }
            }
        } header: { Text("4. Test it") }
    }

    private var settings: some View {
        Section {
            Picker("Thinking", selection: $astro.effort) {
                Text("Fast").tag(Effort.fast)
                Text("Balanced").tag(Effort.balanced)
                Text("Smart").tag(Effort.smart)
            }
            .pickerStyle(.segmented)
            Toggle("Show the AI a picture of the app in front", isOn: $astro.sendsPictures)
            if astro.known?.pictures == false || astro.report?.seesPictures == false {
                Text("This AI can’t see pictures. Astro gives it the names of the controls and the text on the screen, so it can miss things that are only drawn.").foregroundStyle(.orange)
            }
        } header: { Text("Settings") } footer: {
            Text("Fast reacts soonest. Smart thinks longer before each step. Without pictures, Astro only reads the names of buttons and the text on screen.")
        }
    }

    // MARK: - Words

    private var status: String {
        switch astro.connection {
        case .unknown: astro.toDo ?? "Not tested yet"
        case .testing: "Testing…"
        case .good(let ms): "Working. It last answered after \(String(format: "%.1f", Double(ms) / 1000)) seconds"
        case .bad(let why): why
        }
    }

    /// People leave out the "http://", so the address is read the way the connection reads it.
    private var goesTo: String {
        guard isOwn else { return astro.destination }
        return URL(string: HTTPBrain(wire: .openAI, baseURL: astro.address, model: "", key: "").baseURL)?.host ?? astro.destination
    }

    private var findings: [String] {
        if let report = astro.report { return report.lines }
        return [astro.connection == .testing ? "Trying it on a made-up screen. This can take a minute." : ConnectionReport.notTested]
    }

    private var accessTitle: String {
        if isPlan { return "Sign in" }
        if isOwn { return "Enter its address" }
        return astro.provider.needsKey ? "Paste your key" : "Get it ready"
    }

    private var signInName: String {
        if isPlan { return signedIn == true ? "ChatGPT" : "Not signed in" }
        if hasKey { return "API key in your Keychain" }
        return astro.provider.needsKey ? "No key yet" : "No key needed"
    }

    /// Where the service gives out keys.
    private var keyPage: URL? {
        switch astro.provider.id {
        case "openai": URL(string: "https://platform.openai.com/api-keys")
        case "claude": URL(string: "https://platform.claude.com/settings/keys")
        case "gemini": URL(string: "https://aistudio.google.com/apikey")
        case "openrouter": URL(string: "https://openrouter.ai/keys")
        default: nil
        }
    }

    /// Only while no model is picked. An empty one is fine for the ChatGPT plan.
    private var suggestion: String? { isPlan || !astro.model.isEmpty ? nil : astro.provider.suggestion(from: models) }

    // MARK: - What the buttons do

    private func refresh() {
        let service = astro.providerID
        hasKey = astro.key != nil
        signedIn = nil
        Task {
            let found = await astro.signedIn()
            if service == astro.providerID { signedIn = found }
        }
    }

    private func startSignIn() {
        signIn = Task {
            await astro.signIn()
            signIn = nil
            refresh()
        }
    }

    private func saveKey() {
        guard !key.isEmpty else { return }
        if isOwn, astro.provider.keyName(address: astro.address) == nil { note = "Enter the address first. The key is kept for that address only."; return }
        note = astro.save(key: key) ? "" : "The Keychain did not save the key."
        key = ""
        refresh()
    }

    private func removeKey() {
        _ = astro.save(key: "")
        refresh()
    }

    private func loadModels() {
        saveKey()
        loading = true
        note = ""
        let service = astro.providerID, address = astro.address
        Task {
            defer { loading = false }
            do {
                let found = try await astro.models()
                guard service == astro.providerID, address == astro.address else { return }
                models = found
                if found.isEmpty { note = "The service lists no models." }
            } catch {
                guard service == astro.providerID, address == astro.address else { return }
                note = error.localizedDescription
            }
        }
    }
}
