import SwiftUI
import CodexRemoteKit

/// A machine being built, and what to do with it once it is.
struct SetupProgressView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    let machineID: UUID
    /// Hands the window back to the form, so the next New machine starts afresh.
    let onFinished: () -> Void

    /// The pipeline's twelve stages, grouped into the four a person would name.
    private static let steps: [(title: String, last: ProvisionStage)] = [
        ("Create the server", .waitingForSSH),
        ("Install the agents", .installingClaude),
        ("Start the services", .startingClaude),
        ("Connect this Mac", .registeringWithCodex),
    ]

    private var machine: Machine? { state.machines.first { $0.id == machineID } }

    var body: some View {
        Group {
            if let machine {
                content(machine)
            } else {
                ContentUnavailableView("This machine was removed", systemImage: "server.rack")
            }
        }
        .padding(Theme.Space.gutter + Theme.Space.tight)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear(perform: onFinished)
    }

    private func content(_ machine: Machine) -> some View {
        let failed = machine.stage == .failed && !state.provisioningIDs.contains(machineID)
        let ready = machine.stage == .ready
        return VStack(alignment: .leading, spacing: Theme.Space.gutter) {
            VStack(alignment: .leading, spacing: Theme.Space.tight) {
                Text(ready ? "\(machine.name) is ready" : failed ? "\(machine.name) could not be set up"
                                                                 : "Setting up \(machine.name)")
                    .font(.title3.weight(.semibold))
                Text(ready ? "Open it here, or from the menu bar at any time."
                           : failed ? "The server may still exist and be billing. Try again, or remove it from the menu bar."
                                    : "This usually takes a few minutes. You can close this window; setup carries on in the menu bar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if failed {
                Label {
                    Text(machine.lastError ?? "Setup did not finish.")
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                .font(.callout)
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.normal) {
                    ForEach(Self.steps.indices, id: \.self) { step($0, machine) }
                }
            }

            footer(machine, ready: ready, failed: failed)
        }
    }

    private func step(_ index: Int, _ machine: Machine) -> some View {
        let progress = machine.stage.progress
        let isDone = machine.stage == .ready || progress > Self.steps[index].last.progress
        let isCurrent = !isDone && (index == 0 || progress > Self.steps[index - 1].last.progress)
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Space.normal) {
            Group {
                if isCurrent {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                }
            }
            .frame(width: 18)

            VStack(alignment: .leading, spacing: Theme.Space.hairline) {
                Text(Self.steps[index].title)
                    .fontWeight(isCurrent ? .medium : .regular)
                    .foregroundStyle(isDone || isCurrent ? .primary : .secondary)
                if isCurrent {
                    Text(state.lastProgress[machineID] ?? machine.stage.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone ? "done" : isCurrent ? "in progress" : "waiting")
    }

    private func footer(_ machine: Machine, ready: Bool, failed: Bool) -> some View {
        HStack(spacing: Theme.Space.normal) {
            Button("Show Activity") { openWindow(id: CodexRemoteApp.activityWindowID) }
                .buttonStyle(.link)
            Spacer()
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
            if failed {
                Button("Try Again") { state.repair(machine) }
                    .keyboardShortcut(.defaultAction)
            } else if ready {
                if machine.status(of: .claudeCode)?.needsSignIn == true {
                    Button("Sign In to Claude…") {
                        state.claudeSignInTarget = machine
                        openWindow(id: CodexRemoteApp.claudeSignInWindowID)
                    }
                }
                if machine.runs(.codex) {
                    Button("Open in Codex") { state.openInCodex(machine); dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}
