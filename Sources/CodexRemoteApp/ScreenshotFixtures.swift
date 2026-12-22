import AppKit
import SwiftUI
import CodexRemoteKit

/// Deterministic, local-only sample state for capturing documentation screenshots.
/// Debug builds opt in with CODEX_REMOTE_SCREENSHOT_MODE; no account or machine is created.
enum ScreenshotFixtures {
    #if DEBUG
    static let mode = ProcessInfo.processInfo.environment["CODEX_REMOTE_SCREENSHOT_MODE"]
    #else
    static let mode: String? = nil
    #endif

    static var enabled: Bool { mode != nil }

    /// `light` or `dark`, to look at both without changing the Mac's own setting.
    static var appearance: String? { enabled ? ProcessInfo.processInfo.environment["CODEX_REMOTE_APPEARANCE"] : nil }

    /// Draws every window as if it were in front. Taking the focus for real would put whatever
    /// the person at the Mac is typing into the window being captured.
    static func drawWindowsAsActive() {
        #if DEBUG
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        for name in ["isKeyWindow", "isMainWindow", "_hasActiveAppearance", "_hasKeyAppearance"] {
            if let method = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) {
                method_setImplementation(method, imp_implementationWithBlock(yes))
            }
        }
        if let method = class_getInstanceMethod(NSApplication.self, NSSelectorFromString("isActive")) {
            method_setImplementation(method, imp_implementationWithBlock(yes))
        }
        #endif
    }

    /// One machine in every state the list can show.
    private static var everyState: [Machine] {
        func machine(_ name: String, _ kind: ProviderKind, stage: ProvisionStage = .ready,
                     health: ConnectionHealth = .online, up: Bool = true, sessions: Int? = nil,
                     claude: AgentStatus = AgentStatus(kind: .claudeCode, isRunning: true, endpoint: "https://claude.ai/code"),
                     error: String? = nil) -> Machine {
            let spec = MachineSpec(name: name, accountID: hetznerID, providerKind: kind, region: "nbg1",
                                   size: "cx23", image: "ubuntu-24.04")
            return Machine(spec: spec, instanceID: "sample-\(name)",
                           instance: Instance(id: "sample-\(name)", name: name, state: .running,
                                              publicIPv4: "203.0.113.24", region: "nbg1", size: "cx23",
                                              providerKind: kind),
                           stage: stage, health: health, powerIntent: up ? .up : .down, localPort: 14560,
                           sshHostAlias: "codex-remote-\(name)", privateKeyPath: "/sample/key",
                           agentStatuses: [AgentStatus(kind: .codex, isRunning: true), claude],
                           metrics: SystemMetrics(cpuPercent: sessions == 0 ? 2 : 64,
                                                  memoryUsedBytes: sessions == 0 ? 1_503_238_553 : 13_958_643_712,
                                                  memoryTotalBytes: 17_179_869_184),
                           activeSessions: sessions, lastError: error, codexVersion: "codex-cli 0.179.0")
        }
        return [
            machine("research-box", .boat, stage: .installingCodex, health: .unknown),
            machine("api-migration-staging", .hetzner, sessions: 3),
            machine("night-build", .digitalOcean, sessions: 0,
                    claude: AgentStatus(kind: .claudeCode, isRunning: false, detail: "needs sign-in")),
            machine("gpu-lab", .aws, health: .degraded),
            machine("old-prototype", .vultr, stage: .failed, health: .offline,
                    error: "Vultr refused to create the server: your account has reached its limit of 5 instances. Delete one or ask Vultr to raise the limit, then try again."),
            machine("weekend", .linode, health: .offline, up: false),
        ]
    }

    /// Shows the New machine window part-way through building a machine.
    static var setupProgressID: UUID? { provisioningIDs.first }

    static var provisioningIDs: Set<UUID> {
        mode == "states" ? Set(machines.filter { $0.stage == .installingCodex }.map(\.id)) : []
    }

    static let hetznerID = UUID(uuidString: "c9a76e1a-97d7-45fd-a03d-a702b15fa11f")!
    static let awsID = UUID(uuidString: "f19059b4-f967-44a1-9d66-4e0c9e62de20")!

    /// `connect-hetzner` and the like open the connect window for that cloud.
    static var connectKind: ProviderKind? {
        guard let mode, mode.hasPrefix("connect-") else { return nil }
        return ProviderKind(rawValue: String(mode.dropFirst("connect-".count)))
    }

    static let boatID = UUID(uuidString: "6b1f0a52-0c55-4d0e-9a3b-6f2f5f1c7a10")!

    static var accounts: [ProviderAccount] {
        if mode == "empty" || connectKind != nil { return [] }
        if mode == "connected" { return [ProviderAccount(id: hetznerID, kind: .hetzner, label: "Hetzner")] }
        return [
            ProviderAccount(id: hetznerID, kind: .hetzner, label: "Hetzner",
                            verifiedIdentity: ProviderIdentity(accountLabel: "Demo account")),
            ProviderAccount(id: awsID, kind: .aws, label: "AWS",
                            verifiedIdentity: ProviderIdentity(accountLabel: "Demo account")),
            ProviderAccount(id: boatID, kind: .boat, label: "boat",
                            verifiedIdentity: ProviderIdentity(accountLabel: "Demo account")),
        ]
    }

    static var machines: [Machine] {
        if mode == "empty" || mode == "connected" || connectKind != nil { return [] }
        if mode == "states" || mode == "claude-signin" || mode == "pairing" || mode == "removing" { return cachedStates }
        let pausedSpec = MachineSpec(name: "build-eu", accountID: hetznerID,
                                     providerKind: .hetzner, region: "nbg1",
                                     size: "cx23", image: "ubuntu-24.04")
        let workingSpec = MachineSpec(name: "project-west", accountID: awsID,
                                      providerKind: .aws, region: "us-west-2",
                                      size: "t3.large", image: "ubuntu-24.04")
        return [
            Machine(spec: pausedSpec, instanceID: "sample-paused",
                    stage: .ready, health: .offline, powerIntent: .down,
                    localPort: 14560, sshHostAlias: "codex-remote-build-eu",
                    privateKeyPath: "/sample/key"),
            Machine(spec: workingSpec, instanceID: "sample-running",
                    instance: Instance(id: "sample-running", name: "project-west",
                                       state: .running, publicIPv4: "203.0.113.24",
                                       region: "us-west-2", size: "t3.large",
                                       providerKind: .aws),
                    stage: .ready, health: .online, localPort: 14561,
                    sshHostAlias: "codex-remote-project-west",
                    privateKeyPath: "/sample/key",
                    agentStatuses: [
                        AgentStatus(kind: .codex, isRunning: true,
                                    endpoint: "ws://127.0.0.1:14561"),
                        AgentStatus(kind: .claudeCode, isRunning: true,
                                    endpoint: "https://claude.ai/code"),
                    ],
                    metrics: SystemMetrics(cpuPercent: 12, memoryUsedBytes: 1_932_735_283,
                                           memoryTotalBytes: 8_589_934_592),
                    activeSessions: 2, codexVersion: "0.45.0"),
            Machine(spec: MachineSpec(name: "night-build", accountID: boatID, providerKind: .boat,
                                      region: "europe", size: "default", image: "ubuntu-24.04"),
                    instanceID: "sample-idle", stage: .ready, health: .online, localPort: 14562,
                    sshHostAlias: "codex-remote-night-build", privateKeyPath: "/sample/key",
                    agentStatuses: [
                        AgentStatus(kind: .codex, isRunning: true),
                        AgentStatus(kind: .claudeCode, isRunning: true, endpoint: "https://claude.ai/code"),
                    ],
                    metrics: SystemMetrics(cpuPercent: 1, memoryUsedBytes: 966_367_641,
                                           memoryTotalBytes: 8_589_934_592),
                    activeSessions: 0, codexVersion: "0.45.0"),
        ]
    }

    /// Kept, because each machine is given a new id when it is made.
    private static let cachedStates = everyState

    static let capabilities = ProviderCapabilities(
        regions: [Region(slug: "nbg1", name: "Nuremberg, DE"),
                  Region(slug: "hel1", name: "Helsinki, FI")],
        sizes: [InstanceSize(slug: "cx23", name: "CX23", vcpus: 2,
                             memoryGB: 4, diskGB: 40, monthlyPrice: 6.59,
                             currency: "EUR")],
        images: [OSImage(slug: "ubuntu-24.04", name: "Ubuntu 24.04 LTS",
                         family: "ubuntu")],
        recommendedImage: "ubuntu-24.04", recommendedSize: "cx23",
        recommendedRegion: "nbg1"
    )
}

extension View {
    /// SwiftUI dims controls from its own idea of which window is in front.
    @ViewBuilder
    func drawnAsActiveForScreenshots() -> some View {
        if ScreenshotFixtures.appearance == nil { self } else { environment(\.controlActiveState, .key) }
    }
}
