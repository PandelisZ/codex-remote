import SwiftUI
import CodexRemoteKit

/// One machine in the list.
///
/// This is the **content layer**, so it carries no Liquid Glass — Apple is explicit that
/// glass belongs to the controls floating above content, not to the content itself. The
/// single exception is the primary "Open" action, which is the most important functional
/// element in the app and the one place a glass control earns its keep.
struct MachineRow: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow
    let machine: Machine
    let progress: String?
    let isProvisioning: Bool
    let onDelete: () -> Void

    @State private var isExpanded = false
    @State private var isHovering = false
    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var nameFieldFocused: Bool

    /// Opens the sign-in as its own window, so going to the browser and back does not
    /// close it.
    private func openSignIn() {
        state.claudeSignInTarget = machine
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: CodexRemoteApp.claudeSignInWindowID)
    }

    /// Same reasoning as the sign-in: the pairing code has to stay on screen while the
    /// user is over in the Codex app pasting it.
    private func openCodexPairing() {
        state.codexPairingTarget = machine
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: CodexRemoteApp.codexPairingWindowID)
    }

    private var needsClaudeSignIn: Bool {
        machine.status(of: .claudeCode)?.needsSignIn == true
    }

    /// What is wrong and the one button that addresses it, shown without expanding the row.
    /// Burying the fix in the actions menu left a red line and nothing to do about it.
    @ViewBuilder
    private var attention: some View {
        if isProvisioning {
            EmptyView()
        } else if machine.stage == .failed {
            notice(machine.lastError ?? "Setup did not finish.") {
                Button("Try Again") { state.repair(machine) }
                    .help("Run setup again from where it can continue")
            }
        } else if machine.health == .degraded {
            notice("The machine is on, but \(machine.runs(.codex) ? "Codex" : "Claude") is not answering.") {
                Button("Reconnect") { state.reconnect(machine) }
            }
        } else if needsClaudeSignIn, machine.health == .online {
            notice("Claude Code needs a one-off sign-in on this machine.") {
                Button("Sign In…") { openSignIn() }
            }
        }
    }

    private func notice(_ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.normal) {
            Text(text)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            button()
                .controlSize(.small)
        }
        .padding(.leading, Theme.Space.roomy + 30)
        .padding(.trailing, Theme.Space.roomy)
        .padding(.bottom, Theme.Space.normal)
    }

    private var presentation: MachinePresentation {
        MachinePresentation(machine, isProvisioning: isProvisioning)
    }

    /// Only a machine Codex Remote created at a real provider can be powered off and on.
    private var canPowerCycle: Bool {
        machine.spec.providerKind != .existingHost && machine.instanceID != nil && machine.stage == .ready
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            attention
            if isExpanded { details }
        }
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.06 : 0))
                .padding(.horizontal, Theme.Space.snug)
        }
        .onHover { isHovering = $0 }
        .onAppear {
            if ScreenshotFixtures.mode == "expanded", machine.name == "project-west" {
                isExpanded = true
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(machine.name), \(presentation.spokenState)")
    }

    // MARK: - Collapsed

    private var summary: some View {
        HStack(spacing: Theme.Space.normal) {
            StatusIndicator(presentation: presentation, isAnimating: isProvisioning)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                HStack(spacing: Theme.Space.snug) {
                    if isRenaming {
                        TextField("Name", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 160)
                            .focused($nameFieldFocused)
                            .onSubmit(commitRename)
                            .onExitCommand { isRenaming = false }
                    } else {
                        Text(machine.name)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(machine.name)
                    }
                }

                Text(isProvisioning ? machine.stage.label : presentation.label)
                    .font(.caption)
                    .foregroundStyle(machine.stage == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))

                HStack(spacing: Theme.Space.snug) {
                    // The logo already says which cloud, so its name gives way when space is short.
                    ProviderLogo(kind: machine.spec.providerKind, size: 14)
                    ViewThatFits(in: .horizontal) {
                        Text((facts + [providerName]).joined(separator: " · "))
                        Text((facts.isEmpty ? [providerName] : facts).joined(separator: " · "))
                    }
                    .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .help(providerName)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel((facts + [providerName]).joined(separator: ", "))

                if isProvisioning {
                    ProgressView(value: machine.stage.progress)
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                        .padding(.top, Theme.Space.hairline)
                        .accessibilityLabel("Setup progress")
                }
            }

            Spacer(minLength: Theme.Space.tight)

            controls
        }
        .padding(.horizontal, Theme.Space.roomy)
        .padding(.vertical, Theme.Space.normal)
        .contentShape(.rect)
        .onTapGesture {
            withAnimation(.snappy(duration: 0.22)) { isExpanded.toggle() }
        }
    }

    @ViewBuilder
    private var controls: some View {
        if machine.isReady {
            Button("Open") {
                // A Claude-only machine has no launcher to run; its session is the thing
                // to open. Sending it to the Codex path would only ever show an error.
                if machine.runs(.codex) { state.openInCodex(machine) }
                else { state.openInClaude(machine) }
            }
                .nativeGlassButtonStyle()
                .help(machine.runs(.codex) ? "Open \(machine.name) in Codex"
                                           : "Open \(machine.name) in Claude")
        }

        // The pause switch is a content-layer control, so it stays a standard Toggle —
        // Apple's note about transient glass applies to the system's own switch rendering,
        // not to something we should paint on.
        if canPowerCycle {
            Toggle("Running", isOn: Binding(
                get: { machine.powerIntent == .up },
                set: { state.setPower(machine, up: $0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .disabled(isProvisioning)
            .help(machine.powerIntent == .up
                  ? "Pause \(machine.name) — powers the server off at \(machine.spec.providerKind)"
                  : "Resume \(machine.name) — powers the server back on")
            .accessibilityLabel("\(machine.name) running")
        }

        Button {
            withAnimation(.snappy(duration: 0.22)) { isExpanded.toggle() }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                .frame(width: 20, height: Theme.minimumHitTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(isExpanded ? "Hide details" : "Show details")
        .accessibilityLabel("Details for \(machine.name)")
        .accessibilityValue(isExpanded ? "expanded" : "collapsed")
    }

    /// Where it runs and how hard it is working. The state has its own line above, so a long
    /// one can never push these off the end.
    private var facts: [String] {
        if isProvisioning { return progress.map { [$0] } ?? [] }
        guard machine.health == .online, machine.stage == .ready else { return [] }
        var parts: [String] = []
        if let metrics = machine.metrics { parts.append(metrics.summary) }
        if machine.runs(.claudeCode), machine.status(of: .claudeCode)?.isRunning != true, !needsClaudeSignIn {
            parts.append("Claude not running")
        }
        return parts
    }

    private var providerName: String { machine.spec.providerKind.title }

    // MARK: - Expanded

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Space.normal) {
            VStack(alignment: .leading, spacing: Theme.Space.tight) {
                detail("SSH", "ssh \(machine.sshHostAlias)", monospaced: true) { state.copySSHCommand(machine) }
                if let address = machine.instance?.sshAddress {
                    detail("Address", "\(machine.sshUser)@\(address)", monospaced: true)
                }
                detail("Workspace", machine.spec.workspacePath, monospaced: true)
                if machine.spec.providerKind != .existingHost {
                    detail("Server", "\(machine.spec.size) · \(machine.spec.region)")
                }
                if machine.runs(.codex) {
                    detail("Codex", machine.endpoint, monospaced: true) { state.copyConnectCommand(machine) }
                }
                if let version = machine.codexVersion { detail("Version", version) }
            }

            actions
        }
        .padding(.leading, Theme.Space.roomy + 30)
        .padding(.trailing, Theme.Space.roomy)
        .padding(.bottom, Theme.Space.roomy)
    }

    private var actions: some View {
        HStack(spacing: Theme.Space.snug) {
            if machine.isReady {
                // The row's own Open goes to Codex when it is there, so only Claude needs a
                // second button.
                if machine.runs(.codex), machine.runs(.claudeCode) {
                    Button("Open in Claude") { state.openInClaude(machine) }
                        .controlSize(.small)
                        .disabled(machine.claudeSessionURL == nil)
                }
                projectMenu
            }

            Menu {
                if machine.runs(.codex) {
                    Section("Codex") {
                        Button("Open in Terminal") { state.openInTerminal(machine) }
                        Button("Copy `codex --remote` Command") { state.copyConnectCommand(machine) }
                        Button("Pair with Codex…") { openCodexPairing() }
                    }
                }
                if machine.runs(.claudeCode) {
                    Section("Claude Code") {
                        Button("Copy Session Link") { state.copyClaudeSessionURL(machine) }
                            .disabled(machine.claudeSessionURL == nil)
                        Button(needsClaudeSignIn ? "Sign In to Claude…" : "Sign In Again…") { openSignIn() }
                    }
                }
                Divider()
                Button("Reconnect Tunnel") { state.reconnect(machine) }
                Button("Run Setup Again") { state.repair(machine) }
                Button("Rename…") {
                    draftName = machine.name
                    isRenaming = true
                    nameFieldFocused = true
                }
                Divider()
                Button("Remove…", role: .destructive, action: onDelete)
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .controlSize(.small)
            .fixedSize()
            .accessibilityLabel("More actions for \(machine.name)")

            Spacer()
        }
    }

    /// Both agents already record the projects you work on, so this is a pick rather than a
    /// path to remember. Recent first, read when the menu is built.
    private var projectMenu: some View {
        Menu("Send Project") {
            let projects = state.discoverProjects()
            if projects.isEmpty {
                Text("No projects found in Codex or Claude Code")
            } else {
                ForEach(projects) { project in
                    Button("\(project.name)  —  \(project.sourceLabel)") {
                        state.sendProject(project, to: machine)
                    }
                }
            }
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
        .help("Copy a project from this Mac to \(machine.name)")
    }

    private func detail(_ label: String, _ value: String, monospaced: Bool = false,
                        copy: (() -> Void)? = nil) -> some View {
        LabeledContent {
            Text(value)
                .font(monospaced ? .system(size: 11, design: .monospaced) : .caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(value)
            if let copy {
                Button(action: copy) {
                    Image(systemName: "doc.on.doc").font(.system(size: 10))
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .help("Copy the command")
                .accessibilityLabel("Copy \(label) command")
            }
        } label: {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .labeledContentStyle(DetailLineStyle())
    }

    private func commitRename() {
        isRenaming = false
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != machine.name else { return }
        state.rename(machine, to: trimmed)
    }
}

/// Label on the left at a fixed width, value on the right — the shape macOS uses for
/// read-only property lists.
private struct DetailLineStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.snug) {
            configuration.label.frame(width: 68, alignment: .leading)
            configuration.content
            Spacer(minLength: 0)
        }
    }
}
