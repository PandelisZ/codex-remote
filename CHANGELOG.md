# Changelog

What changed in each release of Codex Remote, newest first. Downloads are on the
[releases page](https://github.com/PandelisZ/codex-remote/releases).

## 0.7.0 (23 December 2026)

**Open in Codex, and much faster boat machines.**

### New
- **Open in Codex opens the Codex app.** It adds the machine as a remote, with its workspace as a
  project, without restarting Codex. It used to open a terminal, which is now **Open in Terminal**
  in the machine's More menu.
- **Your second boat machine starts where the first left off.** When setup has to install something,
  such as your extra packages, Codex Remote saves a boat snapshot before any login is copied to the
  machine, and starts the next one from it. This needs a boat plan with saved snapshots; sign in to
  boat again to allow it.

### Improved
- **Faster setup on boat.** The Codex, Claude Code and base packages that boat already provides are
  used instead of being installed again.
- Setup keeps one connection to the machine open instead of making a new one for every step.

### Fixed
- **Extra packages and setup scripts run again.** They have not run since 0.5.1. Run Setup Again on a
  machine to apply them.
- Codex could not write to the workspace on machines whose login is not root, such as boat and AWS.
- Setting up Claude on boat no longer breaks the `claude` command for the machine's own user.

## 0.6.1 (22 December 2026)

**The app keeps itself up to date.**

### New
- **Automatic updates.** New versions download in the background and go in the next time the app
  opens, or when you choose Restart to Update. The app never restarts by itself. You can turn this
  off in Settings, under General.
- Copies installed with Homebrew update themselves too.

### Fixed
- **The Update button works.** It downloaded the new version, then never restarted, so nothing was
  installed. If you have 0.6.0 or earlier, update once by hand: run
  `brew upgrade --cask pandelisz/tap/codex-remote`, or download the new version.

### Security
- An update is only installed if it is signed by Codex Remote's developer. Before, only its checksum
  was checked.

## 0.6.0 (22 December 2026)

**Sign in and go, and an app that shows you what is happening.**

### New
- **boat.dev as a provider.** Sign in with your browser instead of pasting a token. The login
  renews itself. In one live run, a boat machine was created and fully set up in 35 seconds.
- **A simpler first run.** Pick a cloud by its logo, follow two short steps to connect it, and go
  straight on to creating a machine.
- **Add your own cloud.** Each cloud is now a small folder, with a template, a checker and a
  [guide](CONTRIBUTING.md). Services OpenTofu does not support can have their own client, as boat
  does.
- **Watch a machine being built.** The New Machine window stays open and shows each step, then
  offers the machine to you when it is ready.
- **Agents work with the app open.** `codex-remote mcp serve` now runs beside the menu bar app
  instead of being refused by it, and permission changes apply to the agent's next request.
- **Agent Access has its own settings.** Copy the command that connects Claude Code or Codex,
  and choose what agents may change or delete.

### Improved
- Each machine shows its state on its own line, with its load and the logo of its cloud underneath.
- A machine with a problem says what is wrong, next to the button that addresses it.
- Settings are split into Providers, General, Agent Access and Advanced, and every cloud is one
  click away the first time you open them.
- Creating a machine keeps the form open and explains the problem if it cannot start.
- Removing a cloud account asks first.

### Fixed
- Clouds from a provider registry now appear in the app. Before, the registry was read and
  checked but its clouds were never offered.
- Return no longer deletes a server. Deleting takes a deliberate click.
- Advanced options opened only from a small arrow, and not at all with VoiceOver.
- `codex-remote doctor` reported a problem with SSH hosts when there was none.

## 0.5.2 (28 September 2026)

- The standalone window uses the native macOS title bar and toolbar.
- A cleaner first-run layout.

## 0.5.1 (28 September 2026)

- The keychain no longer asks for your password on every launch.
- Faster setup: Codex installs from its prebuilt binary, 5 to 8 seconds where the npm route took
  about 97 on the same machine.
- Extra packages and setup scripts run after the machine is ready instead of holding it up.
- Removing a machine deletes the server Codex Remote created, so nothing keeps billing unseen.
- Codex starts on images that do not log in as root, and a stale OpenTofu workspace repairs
  itself.

## 0.5.0 (27 September 2026)

- Signed with a Developer ID and notarised by Apple, so downloads open normally.
- AWS works from start to finish.
- A real app icon.

## 0.4.1 (27 September 2026)

- OpenTofu installs where the app looks for it.

## 0.4.0 (27 September 2026)

- Codex Remote keeps its files in `~/.codex-remote` rather than inside Codex's own folder, and
  moves existing ones across.

## 0.3.0 (27 September 2026)

- Finds the projects you already work on in Codex and Claude Code, ready to send to a machine.
- The app keeps itself up to date.
- A direct download for people who do not use Homebrew.

## 0.2.0 (27 September 2026)

- An MCP server, so agents can build and manage their own machines within limits you set.
- `codex-remote push` puts a project on a machine, including the `.env` files a clone leaves
  behind.
- Provider definitions can be fetched by URL, pinned to a hash.

## 0.1.0 (27 September 2026)

- The first release: a menu bar app that builds a cloud machine for Codex, Claude Code, or both.
