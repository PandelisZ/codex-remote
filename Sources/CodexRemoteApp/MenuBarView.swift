import SwiftUI
import CodexRemoteKit

/// Content shared by the menu bar popover and its standalone window.
///
/// The popover's own background is already a system material, so the machine list sits on
/// it plainly as content. Liquid Glass appears once, on the action bar at the bottom —
/// that bar is the control layer, and keeping glass to a single grouped container is what
/// Apple means by using the effect sparingly.
struct MenuBarView: View {
    var showsPopoverHeader = true
    @EnvironmentObject private var state: AppState
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    /// Removal is confirmed inline rather than in an alert: an alert raised from a menu bar
    /// popover disappears with the popover as soon as focus moves.
    @State private var pendingDeletion: Machine? = ScreenshotFixtures.mode == "removing" ? ScreenshotFixtures.machines.first : nil
    @State private var promptCopied = false

    var body: some View {
        VStack(spacing: 0) {
            if showsPopoverHeader {
                header
                Divider().opacity(0.5)
            }

            if state.machines.isEmpty {
                emptyState
            } else {
                ScrollView {
                    machineList
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: machineListLimit)
                .fixedSize(horizontal: false, vertical: true)
                .softScrollEdges()
            }

            if case .available(let release) = state.updateOutcome {
                UpdateNotice(release: release).environmentObject(state)
            }

            if let banner = state.banner {
                BannerView(banner: banner) { state.banner = nil }
            }

            Divider().opacity(0.5)

            actionBar
        }
        .frame(width: Theme.popoverWidth)
        .onChange(of: state.machines.count) { pendingDeletion = nil }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: Theme.Space.normal) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Codex Remote")
                    .font(.headline)
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            IconButton(systemName: "arrow.clockwise",
                       help: "Re-read state from every provider") {
                state.refreshFromProviders()
            }
        }
        .padding(.horizontal, Theme.Space.roomy)
        .padding(.top, Theme.Space.roomy)
        .padding(.bottom, Theme.Space.normal)
    }

    private var summary: String {
        if state.machines.isEmpty { return "No machines yet" }
        var parts = ["\(state.onlineCount) of \(state.machines.count) online"]
        if state.isBusy { parts.append("\(state.provisioningIDs.count) setting up") }
        if state.hasFailures { parts.append("needs attention") }
        return parts.joined(separator: " · ")
    }

    /// Keep the title and actions in view even when a short list contains expanded rows,
    /// a long error, or an inline removal confirmation.
    private var machineListLimit: CGFloat {
        min(460, max(220, (NSScreen.main?.visibleFrame.height ?? 800) - 280))
    }

    // MARK: - Content

    private var machineList: some View {
        VStack(spacing: 0) {
            ForEach(state.machines) { machine in
                MachineRow(machine: machine,
                           progress: state.lastProgress[machine.id],
                           isProvisioning: state.provisioningIDs.contains(machine.id),
                           onDelete: { withAnimation(.snappy) { pendingDeletion = machine } })

                if pendingDeletion?.id == machine.id {
                    RemovalConfirmation(machine: machine) { destroy in
                        if let destroy { state.remove(machine, destroyInstance: destroy) }
                        withAnimation(.snappy) { pendingDeletion = nil }
                    }
                }

                if machine.id != state.machines.last?.id {
                    Divider()
                        .opacity(0.4)
                        .padding(.leading, Theme.Space.roomy + 30)
                }
            }
        }
    }

    /// One question at a time: which cloud, then make the machine.
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: Theme.Space.gutter) {
            if let account = state.accounts.first {
                readyToCreate(account)
            } else {
                chooseCloud
            }

            Divider()

            HStack(spacing: Theme.Space.normal) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Or let Codex or Claude guide you")
                    .font(.callout)
                Spacer()
                Button(promptCopied ? "Copied" : "Copy Prompt") { state.copySetupPrompt() }
                    .controlSize(.small)
                    .help("Copy a prompt to paste into your agent. It asks one question at a time.")
            }
        }
        .padding(Theme.Space.gutter)
        .onChange(of: state.setupPromptCopiedAt) { _, _ in
            withAnimation { promptCopied = true }
            Task {
                try? await Task.sleep(nanoseconds: 2_400_000_000)
                withAnimation { promptCopied = false }
            }
        }
    }

    private var chooseCloud: some View {
        VStack(alignment: .leading, spacing: Theme.Space.roomy) {
            VStack(alignment: .leading, spacing: Theme.Space.tight) {
                Text("Where should your machine run?")
                    .font(.title3.weight(.semibold))
                Text("Choose a cloud. Codex and Claude Code are installed for you.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // The one that needs nothing prepared goes first and says so.
            ForEach(clouds.filter { $0.signIn != nil }) { cloud in
                CloudButton(descriptor: cloud, note: "Easiest: sign in with your browser") { connect(cloud.kind) }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.normal), count: 2),
                      spacing: Theme.Space.normal) {
                ForEach(clouds.filter { $0.signIn == nil && $0.kind != .existingHost }) { cloud in
                    CloudButton(descriptor: cloud) { connect(cloud.kind) }
                }
            }

            ForEach(clouds.filter { $0.kind == .existingHost }) { host in
                CloudButton(descriptor: host, note: "Any Linux machine you can reach over SSH") { connect(host.kind) }
            }

            Label("You pay the cloud directly. Nothing is created until you say so.", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var clouds: [ProviderDescriptor] { ProviderRegistry.shared.all }

    private func readyToCreate(_ account: ProviderAccount) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.roomy) {
            HStack(spacing: Theme.Space.normal) {
                ProviderLogo(kind: account.kind, size: 40)
                VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                    Text("\(account.label) is connected")
                        .font(.title3.weight(.semibold))
                    Text("Now create your first machine.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                open(CodexRemoteApp.newMachineWindowID)
            } label: {
                Text("Create a Machine…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private func connect(_ kind: ProviderKind) {
        state.connecting = kind
        open(CodexRemoteApp.connectWindowID)
    }

    // MARK: - Action bar (the control layer)

    private var actionBar: some View {
        HStack(spacing: Theme.Space.tight) {
            // The first-run panel already carries the next step; a second, disabled button for
            // it only raises a question.
            if !state.machines.isEmpty {
                Button {
                    open(CodexRemoteApp.newMachineWindowID)
                } label: {
                    Label("New Machine", systemImage: "plus")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, Theme.Space.normal)
                        .padding(.vertical, Theme.Space.snug)
                }
                .buttonStyle(.plain)
                .glassSurface(.capsule, interactive: true)
                .help("Create a new remote machine")
            }

            Spacer()

            IconButton(systemName: "list.bullet.rectangle", help: "Activity") {
                open(CodexRemoteApp.activityWindowID)
            }
            IconButton(systemName: "gearshape", help: "Settings") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            // Not a power symbol: beside a list of servers with power switches, that reads as
            // turning machines off.
            Menu {
                Button("Check for Updates") { state.checkForUpdate() }
                Button("Copy Setup Prompt for an Agent") { state.copySetupPrompt() }
                Divider()
                Button("Quit Codex Remote") { state.quit() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13))
                    .frame(width: Theme.minimumHitTarget, height: Theme.minimumHitTarget)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
        .padding(.horizontal, Theme.Space.roomy)
        .padding(.vertical, Theme.Space.normal)
        .glassGroup(spacing: Theme.Space.normal)
    }

    /// Opening a window has to bring the app forward too, or it appears behind whatever
    /// the user was in when they clicked the menu bar.
    private func open(_ id: String) {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: id)
    }
}

/// Inline "are you sure" strip. `onChoice(nil)` cancels; `onChoice(true)` also destroys the
/// server at the provider.
struct RemovalConfirmation: View {
    let machine: Machine
    let onChoice: (Bool?) -> Void

    // Not `instanceID != nil`: a provision that failed before the cloud returned an id can
    // still have left a key pair and a security group behind, and those are ours to remove.
    private var canDestroy: Bool { machine.ownsServer }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.normal) {
            Label {
                VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                    Text(canDestroy ? "Remove \(machine.name)?" : "Stop managing \(machine.name)?")
                        .font(.callout.weight(.medium))
                    Text(canDestroy
                         ? "Deleting the server erases everything on it for good. Keeping it only takes it off this list; it goes on billing to your \(machine.spec.providerKind.title) account."
                         : "Codex Remote takes its own services off the machine and leaves the rest alone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }

            HStack(spacing: Theme.Space.snug) {
                Button("Cancel") { onChoice(nil) }
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if canDestroy {
                    // Nothing here answers to Return: a stray keypress must not be able to
                    // delete a server.
                    Button("Keep Server") { onChoice(false) }
                        .controlSize(.small)
                    Button("Delete Server", role: .destructive) { onChoice(true) }
                        .controlSize(.small)
                        .tint(.red)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Remove", role: .destructive) { onChoice(false) }
                        .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, Theme.Space.roomy)
        .padding(.vertical, Theme.Space.normal)
        .background(Color.red.opacity(0.08))
    }
}

struct BannerView: View {
    let banner: AppState.Banner
    let dismiss: () -> Void

    private var tint: Color {
        switch banner.kind {
        case .info: return .accentColor
        case .warning: return .orange
        case .error: return .red
        }
    }

    private var symbol: String {
        switch banner.kind {
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.normal) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            Text(banner.message)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: Theme.Space.tight)

            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Dismiss")
            .accessibilityLabel("Dismiss message")
        }
        .padding(.horizontal, Theme.Space.roomy)
        .padding(.vertical, Theme.Space.normal)
        .background(tint.opacity(0.08))
    }
}


/// A new build is out. Shown in the panel rather than as a notification: it is worth
/// knowing, not worth interrupting anything for.
struct UpdateNotice: View {
    @EnvironmentObject private var state: AppState
    let release: UpdateChecker.Release

    var body: some View {
        HStack(spacing: Theme.Space.snug) {
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                Text(isReady ? "Version \(release.version) is ready" : "Version \(release.version) is available")
                    .font(.caption.weight(.medium))
                Text(detail)
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: Theme.Space.tight)

            if state.updateProgress != nil {
                ProgressView().controlSize(.small)
            } else {
                UpdateButton(release: release).controlSize(.small)
            }
        }
        .padding(.horizontal, Theme.Space.roomy)
        .padding(.vertical, Theme.Space.normal)
        .background(Color.accentColor.opacity(0.08))
    }

    private var isReady: Bool { state.stagedUpdate == release.version }

    private var detail: String {
        if let progress = state.updateProgress { return progress.label }
        if let problem = state.updateError { return problem }
        if !state.canSelfUpdate { return "This copy cannot replace itself." }
        if state.isBusy { return "You can restart once the machine is set up." }
        return isReady ? "Installs the next time the app opens, or restart now."
                       : "Downloads, then restarts the app."
    }
}

/// The one button for an update, in the panel and in Settings.
struct UpdateButton: View {
    @EnvironmentObject private var state: AppState
    let release: UpdateChecker.Release

    var body: some View {
        if state.canSelfUpdate {
            Button(state.stagedUpdate == release.version ? "Restart to Update" : "Update and Restart") {
                state.installUpdate(release)
            }
            .disabled(state.isBusy)
            .help("Machines keep running. They reconnect when the app is back.")
        } else {
            Button("Download") { NSWorkspace.shared.open(Updater.downloadPage) }
        }
    }
}

/// One cloud to choose, as a full-width or half-width button.
private struct CloudButton: View {
    let descriptor: ProviderDescriptor
    var note: String?
    let action: () -> Void
    @State private var hovering = false

    private var name: String {
        descriptor.kind == .existingHost ? "My own server" : descriptor.displayName
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.normal) {
                ProviderLogo(kind: descriptor.kind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let note {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if note != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(Theme.Space.normal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(hovering ? 0.9 : 0.45),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(descriptor.blurb)
        .accessibilityLabel("Connect \(name)" + (note.map { ". \($0)" } ?? ""))
    }
}
