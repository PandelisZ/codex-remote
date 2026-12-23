import Foundation
import SwiftUI
import ServiceManagement
import CodexRemoteKit

/// The SwiftUI-facing view of `MachineManager`. It owns no logic of its own — it
/// republishes the manager's state on the main actor and forwards user intent back down.
@MainActor
final class AppState: ObservableObject {
    @Published private(set) var machines: [Machine] = []
    @Published private(set) var accounts: [ProviderAccount] = []
    @Published private(set) var settings = AppSettings()
    @Published private(set) var activity: [LogLine] = []
    @Published private(set) var provisioningIDs: Set<UUID> = []
    @Published var lastProgress: [UUID: String] = [:]
    @Published var banner: Banner?
    /// The Codex app has Codex Remote's machines on disk but is showing an older list, because
    /// it keeps that file in memory and only re-reads it at launch.
    /// The machine the sign-in window is for. It is a window rather than a sheet because
    /// signing in means leaving for a browser and coming back, and a menu bar popover —
    /// along with anything presented from it — closes as soon as focus moves.
    /// The cloud whose connect window was asked for from the first-run panel.
    @Published var connecting: ProviderKind?
    @Published var claudeSignInTarget: Machine?
    @Published var codexPairingTarget: Machine?
    /// Bumped on each copy so the button can acknowledge it.
    @Published var setupPromptCopiedAt = Date.distantPast
    /// Set once at init so the app delegate — which is created before the scene's
    /// StateObject is reachable — can trigger the launch check.
    static weak var shared: AppState?

    @Published var updateOutcome: UpdateChecker.Outcome?
    @Published var updateProgress: Updater.Progress?
    @Published var updateError: String?
    /// The version downloaded, checked and waiting for a restart.
    @Published var stagedUpdate: String? = Updater.stagedVersion()
    /// False for a copy built from source or in a folder that cannot be written to.
    @Published var canSelfUpdate = true
    @Published var isCheckingForUpdate = false

    struct Banner: Identifiable, Equatable {
        enum Kind: Equatable { case info, warning, error }
        let id = UUID()
        let kind: Kind
        let message: String
    }

    let manager = MachineManager()
    /// Where agents' MCP calls arrive, so they act on this process's machine list.
    private lazy var controlServer = ControlServer(manager: manager)
    private var observerToken: UUID?
    private var logToken: UUID?

    init() {
        AppState.shared = self
        if ScreenshotFixtures.enabled {
            accounts = ScreenshotFixtures.accounts
            machines = ScreenshotFixtures.machines
            provisioningIDs = ScreenshotFixtures.provisioningIDs
            if let id = provisioningIDs.first { lastProgress[id] = "Installing the Codex CLI" }
            if ScreenshotFixtures.mode == "claude-signin" { claudeSignInTarget = machines.first }
            if ScreenshotFixtures.mode == "pairing" { codexPairingTarget = machines.first }
            return
        }
        refresh()
        observerToken = manager.observe { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        logToken = Log.shared.observe { [weak self] line in
            Task { @MainActor in
                guard let self else { return }
                self.activity.append(line)
                if self.activity.count > 400 { self.activity.removeFirst(self.activity.count - 400) }
            }
        }
        activity = Log.shared.recent(limit: 200)
        if manager.start(as: "Codex Remote menu bar app") {
            controlServer.start()
        } else if let holder = manager.runtimeOwner {
            banner = Banner(kind: .warning,
                            message: "\(holder.name) (pid \(holder.pid)) is already managing the tunnels, so this window is read-only. Quit that first.")
        }
        Task { await loadProviderRegistry() }
    }

    private func handle(_ event: MachineManager.Event) {
        switch event {
        case .machinesChanged, .accountsChanged, .settingsChanged:
            refresh()
        case .progress(let progress):
            lastProgress[progress.machineID] = progress.message
            refresh()
        case .failed(_, let message):
            banner = Banner(kind: .error, message: message)
        case .codexAppChanged(let result):
            if result.changedAnything {
                banner = Banner(kind: .info, message: result.summary)
            }
        }
    }

    // MARK: - Claude Code sign-in

    func beginCodexPairing(_ machine: Machine) async throws -> CodexRemoteControl.PairingCode {
        if ScreenshotFixtures.enabled {
            return .init(manualCode: "WXYZ-1234", environmentID: nil, expiresAt: Date().addingTimeInterval(540))
        }
        return try await manager.beginCodexPairing(machine.id)
    }

    func refreshCodexPairing(_ machine: Machine) async throws -> CodexRemoteControl.PairingCode {
        try await manager.refreshCodexPairing(machine.id)
    }

    func beginClaudeSignIn(_ machine: Machine) async throws -> ClaudeLogin.Pending {
        if ScreenshotFixtures.enabled { return .init(authorizeURL: URL(string: "https://claude.ai")!, fifoPath: "", logPath: "") }
        return try await manager.beginClaudeSignIn(machine.id)
    }

    func completeClaudeSignIn(_ machine: Machine, code: String) async throws {
        try await manager.completeClaudeSignIn(machine.id, code: code)
    }

    /// Machines that have Claude installed but are waiting on their one-off sign-in.
    var machinesNeedingClaudeSignIn: [Machine] {
        machines.filter { $0.status(of: .claudeCode)?.needsSignIn == true }
    }

    // MARK: - Codex desktop app

    var codexAppInstalled: Bool { CodexAppRegistrar.isCodexAppInstalled }

    /// False when another process (a `codex-remote` run) holds the runtime lock.
    var ownsRuntime: Bool { manager.ownsRuntime }

    /// Machine names currently listed in the Codex app's own state file.
    var codexAppMachines: [String] { CodexAppRegistrar.registeredMachineNames() }

    func syncCodexApp() {
        do {
            guard let result = try manager.syncCodexApp() else {
                banner = Banner(kind: .warning,
                                message: "Codex app registration is turned off in Settings.")
                return
            }
            banner = Banner(kind: .info, message: result.summary)
        } catch {
            banner = Banner(kind: .error, message: error.localizedDescription)
        }
    }

    /// Opens the Codex app on its Connections page. The list there is what the machines
    /// show up in, once the app has been restarted.
    func openCodexConnections() {
        CodexAppRegistrar.openConnectionsSettings()
    }

    /// Best effort: ask the Codex app to quit so it re-reads the remote list, then bring it
    /// back. The app is free to refuse, and currently does, so this reports honestly
    /// instead of claiming success.
    func restartCodexApp() {
        Task {
            do {
                let result = try await manager.restartCodexApp()
                banner = Banner(kind: .info, message: "Codex app restarted. \(result.summary)")
            } catch {
                banner = Banner(kind: .error, message: error.localizedDescription)
            }
        }
    }

    func refresh() {
        if ScreenshotFixtures.enabled { return }
        machines = manager.machines
        accounts = manager.accounts
        settings = manager.settings
        provisioningIDs = Set(machines.map(\.id).filter { manager.isProvisioning($0) })
    }

    // MARK: - Derived state for the menu bar

    var onlineCount: Int { machines.filter { $0.isReady }.count }
    var hasFailures: Bool { machines.contains { $0.stage == .failed } }
    var isBusy: Bool { !provisioningIDs.isEmpty }

    /// What the menu bar icon should be. It carries real information: how many machines
    /// are actually answering right now.
    var menuBarSymbol: String {
        if hasFailures { return "exclamationmark.triangle.fill" }
        if isBusy { return "arrow.triangle.2.circlepath" }
        if machines.isEmpty { return "server.rack" }
        return onlineCount > 0 ? "server.rack" : "moon.zzz"
    }

    /// What VoiceOver reads for the menu bar item, since the glyph and the count are
    /// decorative on their own.
    var menuBarAccessibilityLabel: String {
        if machines.isEmpty { return "Codex Remote, no machines" }
        if hasFailures { return "Codex Remote, a machine needs attention" }
        if isBusy { return "Codex Remote, setting up \(provisioningIDs.count) machine\(provisioningIDs.count == 1 ? "" : "s")" }
        return "Codex Remote, \(onlineCount) of \(machines.count) machines online"
    }

    // MARK: - Actions

    /// Failure comes back rather than going to the banner, so the form can stay open and say so.
    func createMachine(_ spec: MachineSpec) -> Result<UUID, Error> {
        Result { try manager.createMachine(spec: spec).id }
    }

    func repair(_ machine: Machine) { manager.repair(machine.id) }
    func reconnect(_ machine: Machine) { manager.reconnect(machine.id) }

    func setPower(_ machine: Machine, up: Bool) {
        manager.setPower(machine.id, intent: up ? .up : .down)
    }

    func remove(_ machine: Machine, destroyInstance: Bool) {
        Task {
            do {
                try await manager.removeMachine(machine.id, destroyInstance: destroyInstance)
                banner = Banner(kind: .info,
                                message: destroyInstance
                                    ? "Destroyed \(machine.name) at \(machine.spec.providerKind)."
                                    : "Removed \(machine.name). The server is still running.")
            } catch {
                banner = Banner(kind: .error, message: error.localizedDescription)
            }
        }
    }

    func rename(_ machine: Machine, to name: String) {
        do { try manager.rename(machine.id, to: name) }
        catch { banner = Banner(kind: .error, message: error.localizedDescription) }
    }

    func addAccount(kind: ProviderKind, label: String, secrets: [String: Secret],
                    plainFields: [String: String]) async -> Bool {
        do {
            _ = try await manager.addAccount(kind: kind, label: label,
                                             secrets: secrets, plainFields: plainFields)
            return true
        } catch {
            banner = Banner(kind: .error, message: error.localizedDescription)
            return false
        }
    }

    /// Runs a provider's browser sign-in. Returns nil on success, or what went wrong; a
    /// sign-in the user cancelled from here is neither, and comes back as an empty string.
    func signIn(kind: ProviderKind, label: String, renewing: UUID? = nil) async -> String? {
        do {
            _ = try await manager.signIn(kind: kind, label: label, renewing: renewing) { url in
                Task { @MainActor in NSWorkspace.shared.open(url) }
            }
            NSApp.activate()
            return nil
        } catch {
            if Task.isCancelled || error is CancellationError { return "" }
            NSApp.activate()
            return error.localizedDescription
        }
    }

    func removeAccount(_ account: ProviderAccount) {
        do { _ = try manager.removeAccount(id: account.id) }
        catch { banner = Banner(kind: .error, message: error.localizedDescription) }
    }

    func capabilities(for accountID: UUID,
                      region: String? = nil) async throws -> ProviderCapabilities {
        if ScreenshotFixtures.enabled { return ScreenshotFixtures.capabilities }
        return try await manager.capabilities(for: accountID, region: region)
    }

    func updateSettings(_ transform: @escaping (inout AppSettings) -> Void) {
        manager.updateSettings(transform)
    }

    func refreshFromProviders() {
        Task { await manager.refreshFromProviders() }
    }

    // MARK: - Opening a session

    /// Adds the machine to the Codex desktop app as a remote and shows it there. Without the
    /// app, a terminal session is the next best thing.
    func openInCodex(_ machine: Machine) {
        guard codexAppInstalled else { return openInTerminal(machine) }
        Task {
            do { try await manager.openCodexApp() }
            catch { banner = Banner(kind: .error, message: error.localizedDescription) }
        }
    }

    /// Opens the machine's launcher in Terminal: the Codex CLI, driving the remote agent.
    func openInTerminal(_ machine: Machine) {
        guard FileManager.default.isExecutableFile(atPath: machine.launcherPath) else {
            banner = Banner(kind: .error, message: "\(machine.name) has no launcher yet. Repair it first.")
            return
        }
        let url = URL(fileURLWithPath: machine.launcherPath)
        let configuration = NSWorkspace.OpenConfiguration()
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal,
                                configuration: configuration) { [weak self] _, error in
            if let error {
                Task { @MainActor in
                    self?.banner = .init(kind: .error, message: "Could not open Terminal: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Opens the machine's live Claude session in the browser. A Claude machine has no
    /// local endpoint to launch a terminal against — it lives in the account — so the
    /// session URL is the equivalent of Codex's launcher.
    func discoverProjects() -> [ProjectDiscovery.Found] { ProjectDiscovery.discover(limit: 25) }

    /// Sends a project to a machine, reporting progress through the same banner the rest of
    /// the app uses.
    func sendProject(_ project: ProjectDiscovery.Found, to machine: Machine) {
        banner = Banner(kind: .info, message: "Sending \(project.name) to \(machine.name)…")
        Task {
            do {
                let destination = try await manager.syncProject(machine.id, localPath: project.path)
                banner = Banner(kind: .info, message: "\(project.name) is at \(destination) on \(machine.name).")
            } catch {
                banner = Banner(kind: .error, message: error.localizedDescription)
            }
        }
    }

    /// `quietly` is the launch check: it reports an update but never an error, because a
    /// laptop that opened on a plane should not greet you with a failed network call.
    /// Picks up clouds published since this build, or in the user's own registry.
    func loadProviderRegistry(force: Bool = false) async {
        guard !ScreenshotFixtures.enabled, let url = URL(string: settings.providerRegistryURL),
              let loaded = await RemoteProviderRegistry.shared.load(from: url, force: force) else { return }
        ProviderRegistry.shared.add(loaded.document)
        objectWillChange.send()
    }

    func checkForUpdate(quietly: Bool = false) {
        guard !isCheckingForUpdate, updateProgress == nil else { return }
        isCheckingForUpdate = true
        if !quietly { updateError = nil }
        Task {
            defer { isCheckingForUpdate = false }
            do {
                let outcome = try await UpdateChecker.check()
                updateOutcome = outcome
                switch outcome {
                case .upToDate:
                    if !quietly {
                        banner = Banner(kind: .info, message: "Codex Remote \(CodexRemoteVersion.current) is the latest version.")
                    }
                case .available(let release):
                    canSelfUpdate = await Task.detached { Updater.canReplace() }.value
                    if settings.automaticUpdates { await downloadUpdate(release, quietly: quietly) }
                case .needsNewerMacOS:
                    break
                }
            } catch {
                if !quietly { updateError = error.localizedDescription }
            }
        }
    }

    /// Downloads and checks a release. Nothing is installed until a restart.
    private func downloadUpdate(_ release: UpdateChecker.Release, quietly: Bool) async {
        guard canSelfUpdate, stagedUpdate != release.version, updateProgress == nil else { return }
        updateProgress = .downloading
        defer { updateProgress = nil }
        do {
            try await Updater.stage(release) { progress in
                Task { @MainActor in
                    if self.updateProgress != nil { self.updateProgress = progress }
                }
            }
            stagedUpdate = release.version
            Log.shared.info("update", "Version \(release.version) is downloaded and ready to install.")
        } catch {
            Log.shared.warn("update", error.localizedDescription)
            if !quietly { updateError = error.localizedDescription }
        }
    }

    /// Installs and restarts, downloading first if that has not happened yet.
    func installUpdate(_ release: UpdateChecker.Release) {
        guard !isBusy else { return }
        updateError = nil
        Task {
            await downloadUpdate(release, quietly: false)
            // Setting up a machine may have started during the download; quitting would
            // abandon it. The update is still there for afterwards.
            guard stagedUpdate == release.version, !isBusy else { return }
            do {
                updateProgress = .relaunching
                try Updater.installStaged()
                // The swap waits for this process to go, so without this nothing happens.
                quit()
            } catch {
                updateProgress = nil
                stagedUpdate = nil
                updateError = error.localizedDescription
            }
        }
    }

    func setAutomaticUpdates(_ enabled: Bool) {
        updateSettings { $0.automaticUpdates = enabled }
        if enabled {
            checkForUpdate(quietly: true)
        } else if updateProgress == nil {
            // Otherwise the one already downloaded would still go in at the next launch.
            Updater.discardStaged()
            stagedUpdate = nil
        }
    }

    func copySetupPrompt() {
        let cli = Bundle.main.url(forAuxiliaryExecutable: "codex-remote")?.path ?? "codex-remote"
        let prompt = SetupPrompt.firstMachine(hasAccount: !accounts.isEmpty, cliPath: cli)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        setupPromptCopiedAt = Date()
    }

    func openInClaude(_ machine: Machine) {
        guard let url = machine.claudeSessionURL.flatMap(URL.init(string:)) else {
            banner = Banner(kind: .warning,
                            message: "\(machine.name) has no Claude session yet. Sign it in first.")
            return
        }
        NSWorkspace.shared.open(url)
    }

    func copyClaudeSessionURL(_ machine: Machine) {
        guard let url = machine.claudeSessionURL else {
            banner = Banner(kind: .warning, message: "\(machine.name) has no Claude session yet.")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
        banner = Banner(kind: .info, message: "Copied the Claude session link.")
    }

    func copyConnectCommand(_ machine: Machine) {
        let command = CodexRegistrar.connectCommand(for: machine)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        banner = Banner(kind: .info, message: "Copied: \(command)")
    }

    func copySSHCommand(_ machine: Machine) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("ssh \(machine.sshHostAlias)", forType: .string)
        banner = Banner(kind: .info, message: "Copied: ssh \(machine.sshHostAlias)")
    }

    func revealLogs() {
        NSWorkspace.shared.selectFile(Paths.logsDir.appendingPathComponent("codex-remote.log").path,
                                      inFileViewerRootedAtPath: Paths.logsDir.path)
    }

    // MARK: - Local integration

    var shellIntegrationInstalled: Bool { CodexRegistrar.shellIntegrationInstalled() }

    func installShellIntegration() {
        do {
            try CodexRegistrar.installShellIntegration()
            banner = Banner(kind: .info, message: "Added Codex Remote to ~/.zshrc. Open a new terminal to pick it up.")
        } catch {
            banner = Banner(kind: .error, message: error.localizedDescription)
        }
    }

    var launchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            updateSettings { $0.launchAtLogin = enabled }
        } catch {
            banner = Banner(kind: .error,
                            message: "Could not change the login item: \(error.localizedDescription)")
        }
    }

    func quit() {
        controlServer.stop()
        manager.shutdown()
        NSApplication.shared.terminate(nil)
    }
}
