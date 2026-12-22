import SwiftUI
import CodexRemoteKit

struct SettingsView: View {
    private enum Pane: Hashable { case providers, general, agents, advanced }
    @State private var pane: Pane = ScreenshotFixtures.mode == "agents" ? .agents : .providers

    var body: some View {
        TabView(selection: $pane) {
            Tab("Providers", systemImage: "cloud", value: Pane.providers) {
                ProviderSettings()
            }
            Tab("General", systemImage: "gearshape", value: Pane.general) {
                GeneralSettings()
            }
            Tab("Agent Access", systemImage: "person.badge.key", value: Pane.agents) {
                AgentAccessSettings()
            }
            Tab("Advanced", systemImage: "slider.horizontal.3", value: Pane.advanced) {
                AdvancedSettings()
            }
        }
        // macOS settings windows size to their content rather than being resized by hand.
        .frame(width: 580, height: 460)
    }
}

// MARK: - Providers

struct ProviderSettings: View {
    @EnvironmentObject private var state: AppState
    @State private var addingKind: ProviderKind?
    @State private var renewing: ProviderAccount?
    @State private var removing: ProviderAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.accounts.isEmpty {
                Form {
                    Section {
                        ForEach(ProviderRegistry.shared.all) { descriptor in
                            providerRow(descriptor)
                        }
                    } header: {
                        Text("Connect a provider")
                    } footer: {
                        SectionNote("Machines run on your own account and the provider bills you directly. Tokens and sign-ins are kept in your login keychain and are only sent to that provider.")
                    }
                }
                .formStyle(.grouped)
                .softScrollEdges()
            } else {
                Form {
                    Section {
                        ForEach(state.accounts) { account in
                            accountRow(account)
                        }
                    } header: {
                        Text("Accounts")
                    } footer: {
                        SectionNote("Tokens are kept in your login keychain, and picked up from your shell if you export them there. They are never written into Codex Remote's files or into OpenTofu's state.")
                    }
                }
                .formStyle(.grouped)
                .softScrollEdges()
            }

            if !state.accounts.isEmpty {
                Divider()
                HStack {
                    Menu {
                        ForEach(ProviderRegistry.shared.all) { descriptor in
                            Button(descriptor.displayName) { addingKind = descriptor.kind }
                        }
                    } label: {
                        Label("Add Account", systemImage: "plus")
                    }
                    .fixedSize()
                    Spacer()
                }
                .padding(12)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .showsBanner()
        .confirmationDialog("Remove \(removing?.label ?? "this account")?",
                            isPresented: Binding(get: { removing != nil },
                                                 set: { if !$0 { removing = nil } }),
                            presenting: removing) { account in
            Button("Remove Account", role: .destructive) { state.removeAccount(account) }
        } message: { account in
            Text(ProviderRegistry.shared.descriptor(for: account.kind)?.signIn == nil
                 ? "Its token is deleted from your keychain. You will need the token again to add the account back."
                 : "Codex Remote signs out and gives up its access. You can sign in again at any time.")
        }
        .sheet(item: $addingKind) { kind in
            AddAccountSheet(kind: kind).environmentObject(state)
        }
        .sheet(item: $renewing) { account in
            AddAccountSheet(kind: account.kind, renewing: account).environmentObject(state)
        }
    }

    /// The first screen anyone sees here, so every cloud is one click away rather than
    /// behind a menu.
    private func providerRow(_ descriptor: ProviderDescriptor) -> some View {
        HStack(spacing: Theme.Space.normal) {
            ProviderLogo(kind: descriptor.kind)

            VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                Text(descriptor.displayName).font(.body.weight(.medium))
                Text(descriptor.blurb)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: Theme.Space.normal)

            Button(descriptor.signIn == nil ? "Connect…" : "Sign In…") { addingKind = descriptor.kind }
                .controlSize(.small)
                .accessibilityLabel("Connect \(descriptor.displayName)")
        }
        .padding(.vertical, Theme.Space.tight)
    }

    @ViewBuilder
    private func accountRow(_ account: ProviderAccount) -> some View {
        HStack(spacing: Theme.Space.normal) {
            ProviderLogo(kind: account.kind)

            VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                Text(account.label).font(.body.weight(.medium))
                Text(detail(for: account))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: Theme.Space.normal)

            Text("\(machineCount(account)) machine\(machineCount(account) == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if ProviderRegistry.shared.descriptor(for: account.kind)?.signIn != nil {
                Button("Sign In Again") { renewing = account }
                    .buttonStyle(.borderless)
                    .help("Renew the connection if \(account.label) has stopped accepting it")
            }

            Button(role: .destructive) {
                removing = account
            } label: {
                Image(systemName: "trash")
                    .frame(width: Theme.minimumHitTarget, height: Theme.minimumHitTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(machineCount(account) > 0)
            .help(machineCount(account) > 0
                  ? "Delete this account's machines first"
                  : "Forget this account and its token")
            .accessibilityLabel("Remove \(account.label)")
        }
        .padding(.vertical, Theme.Space.tight)
    }

    private func machineCount(_ account: ProviderAccount) -> Int {
        state.machines.filter { $0.spec.accountID == account.id }.count
    }

    private func detail(for account: ProviderAccount) -> String {
        var parts = account.label.localizedCaseInsensitiveContains(account.kind.title) ? [] : [account.kind.title]
        if let identity = account.verifiedIdentity {
            parts.append(identity.accountLabel)
            if let extra = identity.detail { parts.append(extra) }
        }
        return parts.joined(separator: " · ")
    }
}

extension ProviderKind: @retroactive Identifiable {
    public var id: String { rawValue }
}

/// The connect window opened from the first-run panel. Connecting the first cloud leads
/// straight on to creating a machine, since that is why anyone is here.
struct ConnectHost: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let kind = state.connecting {
            AddAccountSheet(kind: kind) { openWindow(id: CodexRemoteApp.newMachineWindowID) }
                .id(kind)
        } else {
            ContentUnavailableView("Choose a cloud", systemImage: "cloud",
                                   description: Text("Open Codex Remote from the menu bar and pick one."))
                .frame(width: 460, height: 260)
        }
    }
}

struct AddAccountSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let kind: ProviderKind
    /// The account being signed in to again, when this is not a new one.
    var renewing: ProviderAccount?
    var onConnected: () -> Void = {}

    @State private var label = ""
    @State private var signInTask: Task<Void, Never>?
    @State private var values: [String: String] = [:]
    @State private var verifying = false
    @State private var error: String?

    private var descriptor: ProviderDescriptor? { ProviderRegistry.shared.descriptor(for: kind) }

    private var name: String { kind == .existingHost ? "your own server" : kind.title }
    private var usesBrowser: Bool { descriptor?.signIn != nil }
    /// A name only matters once there are two accounts to tell apart.
    private var needsLabel: Bool { renewing == nil && state.accounts.contains { $0.kind == kind } }
    private var helpURL: URL? { descriptor?.tokenHelpURL.flatMap(URL.init(string:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.gutter) {
            HStack(spacing: Theme.Space.roomy) {
                ProviderLogo(kind: kind, size: 44)
                VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                    Text(renewing == nil ? "Connect \(name)" : "Sign in to \(name) again")
                        .font(.title3.weight(.semibold))
                    Text(descriptor?.blurb ?? "")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if usesBrowser {
                step(1, "Sign in and approve Codex Remote",
                     "Your browser opens. Leave every permission ticked so machines can be created, paused and deleted.")
                step(2, "Come back here", "This window continues by itself.")
            } else if kind == .existingHost {
                fields
            } else {
                step(1, "Create access for Codex Remote", tokenHelp) {
                    if let helpURL {
                        Button { NSWorkspace.shared.open(helpURL) } label: {
                            Label("Open \(name)", systemImage: "arrow.up.forward")
                        }
                    }
                }
                step(2, (descriptor?.credentialFields.count ?? 0) > 1 ? "Paste them here" : "Paste it here", "Kept in your Mac's keychain, never in a file.") { fields }
            }

            if needsLabel {
                TextField("Name this account", text: $label, prompt: Text("Name, to tell it from your other \(name) account"))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Account name")
            }

            if let error {
                Label {
                    Text(error).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.callout)
                .foregroundStyle(.red)
            }

            HStack(spacing: Theme.Space.normal) {
                if verifying {
                    ProgressView().controlSize(.small)
                    Text(usesBrowser ? "Waiting for your browser…" : "Checking with \(name)…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(descriptor?.signIn?.buttonTitle ?? "Connect") {
                    signInTask = Task { await add() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(verifying || !hasRequiredFields)
            }
        }
        .padding(Theme.Space.gutter + Theme.Space.tight)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        // Closing the sheet has to stop waiting, or an approval given later in a forgotten
        // tab would still add the account.
        .onDisappear { signInTask?.cancel() }
    }

    /// One field explains itself in the first step; several each keep their own line.
    private var tokenHelp: String {
        let secrets = descriptor?.credentialFields ?? []
        return secrets.count == 1 ? secrets[0].help : "Then copy across the values asked for below."
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Space.normal) {
            ForEach(descriptor?.credentialFields ?? []) { field in
                VStack(alignment: .leading, spacing: Theme.Space.tight) {
                    if (descriptor?.credentialFields.count ?? 0) > 1 {
                        Text(field.label + (field.isOptional ? " (optional)" : "")).font(.callout)
                    }
                    Group {
                        if field.style == .secret {
                            SecureField(field.label, text: binding(field.key), prompt: Text(prompt(for: field)))
                        } else {
                            TextField(field.label, text: binding(field.key), prompt: Text(prompt(for: field)))
                        }
                    }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(field.label)
                    if let note = note(for: field) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func prompt(for field: CredentialField) -> String {
        (descriptor?.credentialFields.count ?? 0) > 1 ? "" : field.label
    }

    private func note(for field: CredentialField) -> String? {
        if let env = field.environmentVariable,
           !(ProcessInfo.processInfo.environment[env] ?? "").isEmpty {
            return "Found $\(env) in your shell. Leave this empty to use it."
        }
        return (descriptor?.credentialFields.count ?? 0) > 1 ? field.help : nil
    }

    private func step(_ number: Int, _ title: String, _ detail: String,
                      @ViewBuilder content: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.normal) {
            Text("\(number)")
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: .circle)
            VStack(alignment: .leading, spacing: Theme.Space.snug) {
                VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                    Text(title).font(.body.weight(.medium))
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content()
            }
        }
    }

    private var hasRequiredFields: Bool {
        (descriptor?.credentialFields ?? []).allSatisfy { field in
            if field.isOptional { return true }
            if !(values[field.key] ?? "").isEmpty { return true }
            // An env var counts: the token may already be exported in the environment.
            if let env = field.environmentVariable,
               !(ProcessInfo.processInfo.environment[env] ?? "").isEmpty { return true }
            return false
        }
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    private func add() async {
        guard let descriptor else { return }
        verifying = true
        error = nil
        defer { verifying = false }

        if descriptor.signIn != nil {
            let failure = await state.signIn(kind: kind, label: label.isEmpty ? descriptor.displayName : label,
                                             renewing: renewing?.id)
            if let failure { error = failure.isEmpty ? nil : failure } else { onConnected(); dismiss() }
            return
        }

        var secrets: [String: Secret] = [:]
        var plain: [String: String] = [:]
        for field in descriptor.credentialFields {
            var raw = values[field.key] ?? ""
            if raw.isEmpty, let env = field.environmentVariable {
                raw = ProcessInfo.processInfo.environment[env] ?? ""
            }
            if raw.isEmpty { continue }
            if field.style == .secret { secrets[field.key] = Secret(raw) } else { plain[field.key] = raw }
        }

        let name = label.isEmpty ? descriptor.displayName : label
        // The manager verifies the credentials before it keeps them, so a bad token
        // surfaces here rather than halfway through a provision.
        if await state.addAccount(kind: kind, label: name, secrets: secrets, plainFields: plain) {
            onConnected()
            dismiss()
        } else {
            error = state.banner?.message ?? "Could not verify those credentials."
            state.banner = nil
        }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Open Codex Remote at login", isOn: Binding(
                    get: { state.launchAtLoginEnabled },
                    set: { state.setLaunchAtLogin($0) }
                ))
                .help("Tunnels only exist while Codex Remote is running, so machines show as offline until it starts.")
            }

            Section {
                LabeledContent("Version") {
                    Text(CodexRemoteVersion.current).monospacedDigit()
                }

                switch state.updateOutcome {
                case .available(let release):
                    LabeledContent("Available") {
                        Text("\(release.version)").monospacedDigit()
                    }
                    if let progress = state.updateProgress {
                        HStack(spacing: Theme.Space.snug) {
                            ProgressView().controlSize(.small)
                            Text(label(for: progress)).foregroundStyle(.secondary)
                        }
                    } else {
                        HStack {
                            Button("Update and Restart") { state.installUpdate(release) }
                                .buttonStyle(.borderedProminent)
                            Spacer()
                        }
                    }

                case .managedByHomebrew(let release):
                    // Replacing the bundle here would leave brew's records pointing at a
                    // version that is no longer installed.
                    LabeledContent("Available") {
                        Text("\(release.version) — installed by Homebrew").monospacedDigit()
                    }
                    HStack {
                        Button("Copy Upgrade Command") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(UpdateChecker.homebrewUpgradeCommand, forType: .string)
                            state.banner = AppState.Banner(kind: .info, message: "Copied. Run it in a terminal.")
                        }
                        Spacer()
                    }

                default:
                    HStack {
                        Button("Check for Updates") { state.checkForUpdate() }
                            .disabled(state.isCheckingForUpdate)
                        if state.isCheckingForUpdate { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                }

                if let problem = state.updateError {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Updates")
            } footer: {
                SectionNote("Checked against codexremote.io/latest.json. A download is only installed if it matches the SHA-256 published there.")
            }

            Section("Codex desktop app") {
                if state.codexAppInstalled {
                    Toggle("Add machines to Codex's Remotes", isOn: Binding(
                        get: { state.settings.registerWithCodexApp },
                        set: { value in state.updateSettings { $0.registerWithCodexApp = value } }
                    ))
                    .help("Writes each ready machine into the Codex app's own remote list, with the workspace pre-added as a project.")

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.codexAppMachines.isEmpty
                                 ? "No machines registered yet"
                                 : "In Codex: \(state.codexAppMachines.joined(separator: ", "))")
                            Text("Codex re-reads this list when it launches, so a newly added machine appears after you quit and reopen it.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button("Sync Now") { state.syncCodexApp() }
                            .controlSize(.small)
                    }
                } else {
                    Text("The Codex desktop app isn't installed. Machines still work from the terminal with the generated launchers.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Shell") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.shellIntegrationInstalled
                             ? "Shell integration installed"
                             : "Shell integration not installed")
                        Text("Puts `codex-attach` and one launcher per machine on your PATH.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !state.shellIntegrationInstalled {
                        Button("Add to ~/.zshrc") { state.installShellIntegration() }
                            .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .showsBanner()
    }
}

// MARK: - Agent access

struct AgentAccessSettings: View {
    @EnvironmentObject private var state: AppState

    private var binary: String {
        Bundle.main.url(forAuxiliaryExecutable: "codex-remote")?.path ?? "codex-remote"
    }

    var body: some View {
        Form {
            Section {
                connect("Claude Code", command: "claude mcp add codex-remote -- '\(binary)' mcp serve")
                connect("Codex", command: "codex mcp add codex-remote -- '\(binary)' mcp serve")
            } header: {
                Text("Connect an agent")
            } footer: {
                SectionNote("Paste the command into a terminal once. The agent can then see your machines, their health and your providers' prices.")
            }

            Section {
                permission("Create and change machines",
                           "Creating a machine spends money on your cloud account. This also lets agents run commands on machines, pause them and send projects.",
                           isOn: Binding(get: { state.settings.mcpAllowWrites },
                                         set: { value in state.updateSettings { $0.mcpAllowWrites = value } }))
                permission("Delete machines",
                           "Deletes the server and everything on it. This cannot be undone.",
                           isOn: Binding(get: { state.settings.mcpAllowDestroy && state.settings.mcpAllowWrites },
                                         set: { value in state.updateSettings { $0.mcpAllowDestroy = value } }))
                    .disabled(!state.settings.mcpAllowWrites)
            } header: {
                Text("What agents may do")
            } footer: {
                SectionNote("Applies to the agent's next request; nothing needs restarting.")
            }
        }
        .formStyle(.grouped)
        .showsBanner()
    }

    private func connect(_ name: String, command: String) -> some View {
        LabeledContent(name) {
            Button("Copy Command") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                state.banner = AppState.Banner(kind: .info, message: "Copied. Run it in a terminal to connect \(name).")
            }
            .accessibilityLabel("Copy the command for \(name)")
        }
    }

    private func permission(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
            Text(detail)
        }
    }
}

// MARK: - Advanced

struct AdvancedSettings: View {
    @EnvironmentObject private var state: AppState
    @State private var basePort = ""
    @State private var codexPin = ""
    @State private var workspace = ""
    @State private var pollSeconds = 15.0
    /// Until the saved values are in the fields, the empty ones must not be saved over them.
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case workspace, codexPin, basePort }

    var body: some View {
        Form {
            Section("Defaults for new machines") {
                TextField("Workspace path", text: $workspace, prompt: Text(MachineSpec.defaultWorkspacePath))
                    .focused($focus, equals: .workspace)
                    .onSubmit(save)
                TextField("Pin Codex version", text: $codexPin, prompt: Text("latest"))
                    .focused($focus, equals: .codexPin)
                    .onSubmit(save)
                    .help("npm version installed on each machine, e.g. 0.157.0. Blank installs the latest.")
            }

            Section("Networking") {
                TextField("First local port", text: $basePort)
                    .focused($focus, equals: .basePort)
                    .onSubmit(save)
                    .help("Each machine gets the next free loopback port from here for its SSH tunnel.")
                if validPort == nil {
                    Text("Use a port from 1025 to 64999. Still using \(String(state.settings.basePort)).")
                        .font(.caption).foregroundStyle(.red)
                }

                LabeledContent("Health check") {
                    VStack(alignment: .trailing, spacing: Theme.Space.hairline) {
                        Slider(value: $pollSeconds, in: 5...120, step: 5) {
                            Text("Health check interval")
                        } onEditingChanged: { editing in
                            if !editing {
                                state.updateSettings { $0.healthPollSeconds = Int(pollSeconds) }
                            }
                        }
                        .labelsHidden()
                        .frame(width: 220)
                        Text("Every \(Int(pollSeconds)) seconds")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            RegistrySection()

            Section {
                LabeledContent("Machine list", value: (Paths.machinesFile.path as NSString).abbreviatingWithTildeInPath)
                LabeledContent("SSH hosts", value: (Paths.sshConfig.path as NSString).abbreviatingWithTildeInPath)
                LabeledContent("Launchers", value: (Paths.binDir.path as NSString).abbreviatingWithTildeInPath)
                LabeledContent("SSH key", value: (SSHKeyManager.defaultPrivateKeyURL.path as NSString).abbreviatingWithTildeInPath)
            } header: {
                Text("On disk")
            } footer: {
                SectionNote("Provider tokens and per-machine app-server tokens are in the login keychain, never in these files.")
            }
        }
        .formStyle(.grouped)
        .showsBanner()
        // Saved on the way out of a field, not only on Return: an edit that looks accepted
        // and is then dropped when the window closes is worse than no field at all.
        .onChange(of: focus) { save() }
        .onDisappear(perform: save)
        .task {
            basePort = String(state.settings.basePort)
            codexPin = state.settings.codexVersionPin ?? ""
            workspace = state.settings.defaultWorkspacePath
            pollSeconds = Double(state.settings.healthPollSeconds)
            loaded = true
        }
    }

    private var validPort: Int? {
        guard loaded else { return state.settings.basePort }
        return Int(basePort.trimmingCharacters(in: .whitespaces)).flatMap { (1025..<65000).contains($0) ? $0 : nil }
    }

    private func save() {
        guard loaded else { return }
        let path = workspace.trimmingCharacters(in: .whitespaces)
        let pin = codexPin.trimmingCharacters(in: .whitespaces)
        var updated = state.settings
        updated.defaultWorkspacePath = path.isEmpty ? MachineSpec.defaultWorkspacePath : path
        updated.codexVersionPin = pin.isEmpty ? nil : pin
        if let validPort { updated.basePort = validPort }
        guard updated.defaultWorkspacePath != state.settings.defaultWorkspacePath
                || updated.codexVersionPin != state.settings.codexVersionPin
                || updated.basePort != state.settings.basePort else { return }
        state.updateSettings { [updated] in
            $0.defaultWorkspacePath = updated.defaultWorkspacePath
            $0.codexVersionPin = updated.codexVersionPin
            $0.basePort = updated.basePort
        }
    }
}

/// Where the catalogue of clouds comes from.
///
/// A registry supplies OpenTofu HCL that runs against the credentials you gave it, so
/// switching to a new one is a deliberate act: the URL is checked and summarised before it
/// is saved, and nothing changes until you accept what came back.
private func label(for progress: Updater.Progress) -> String {
    switch progress {
    case .downloading: return "Downloading…"
    case .verifying: return "Checking the download…"
    case .installing: return "Installing…"
    case .relaunching: return "Restarting…"
    }
}

struct RegistrySection: View {
    @EnvironmentObject private var state: AppState

    @State private var draft = ""
    @State private var checking = false
    @State private var found: ProviderRegistryDocument?
    @State private var problem: String?
    @State private var loadedNote: String?

    private var official: String { RemoteProviderRegistry.officialURL.absoluteString }
    private var isDirty: Bool { draft != state.settings.providerRegistryURL }

    var body: some View {
        Section {
            TextField("Registry URL", text: $draft, prompt: Text(official))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .onSubmit { Task { await check() } }

            HStack(spacing: Theme.Space.snug) {
                Button("Check") { Task { await check() } }
                    .disabled(checking || draft.trimmingCharacters(in: .whitespaces).isEmpty)
                if isDirty, found != nil {
                    Button("Use This Registry") { save() }
                        .buttonStyle(.borderedProminent)
                }
                if draft != official {
                    Button("Reset to Official") {
                        draft = official
                        found = nil
                        problem = nil
                    }
                }
                if checking { ProgressView().controlSize(.small) }
                Spacer()
            }

            if let found {
                LabeledContent("Found") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(found.name) — \(found.providers.count) provider\(found.providers.count == 1 ? "" : "s")")
                        Text(found.providers.map(\.displayName).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let loadedNote {
                Text(loadedNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Provider registry")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("New clouds arrive here without an app update. Point this at your own registry to add private ones.")
                Text("Only use a registry you trust. It decides what is created with the cloud accounts you connect to it.")
                Link("Registry format", destination: URL(string: "https://github.com/PandelisZ/codex-remote/blob/main/docs/registry.md")!)
            }
            .noteStyle()
        }
        .task {
            draft = state.settings.providerRegistryURL
            if let loaded = await RemoteProviderRegistry.shared.cachedDocument() {
                loadedNote = loaded.fromCache
                    ? "Using a cached copy from \(loaded.fetchedAt.formatted(date: .abbreviated, time: .shortened))."
                    : nil
            }
        }
    }

    private func check() async {
        guard let url = URL(string: draft.trimmingCharacters(in: .whitespaces)) else {
            problem = "That is not a URL."
            return
        }
        checking = true
        problem = nil
        found = nil
        do {
            let document = try await RemoteProviderRegistry.shared.preview(url)
            // Without its definition, a cloud's machines could no longer be managed or deleted.
            let offered = Set(document.providers.map(\.id))
            if let orphan = state.accounts.first(where: {
                !ProviderRegistry.shared.isBuiltIn($0.kind) && !offered.contains($0.kind.rawValue)
            }) {
                problem = "This registry does not include \(orphan.kind.title), which your account \u{201C}\(orphan.label)\u{201D} uses. Remove that account first."
            } else {
                found = document
            }
        } catch {
            problem = error.localizedDescription
        }
        checking = false
    }

    private func save() {
        let url = draft.trimmingCharacters(in: .whitespaces)
        state.updateSettings { $0.providerRegistryURL = url }
        found = nil
        Task {
            await state.loadProviderRegistry(force: true)
            loadedNote = "Saved. These clouds are in the list above."
        }
    }
}
