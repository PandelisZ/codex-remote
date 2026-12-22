# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

The site at codexremote.io is the designed web surface: static HTML in `site/`, no build
step, deployed by GitHub Actions when it lands on `main`. The app is a native macOS 15+
menu bar app in Swift and SwiftUI and follows Apple's Human Interface Guidelines; its rules
are in `docs/design.md`.

## Users

Developers who already use Codex or Claude Code daily and have hit the limits of their
laptop: long builds, memory, "I want this to keep running while the lid is shut", or work
that should not happen on the machine they take to a café.

They are at a desk, mid-task, and have just realised this job wants a bigger machine. They
are not shopping for infrastructure; they want to keep working. They bring their own cloud
account and pay the provider directly.

## Product Purpose

Codex Remote is a macOS menu bar app that provisions a cloud server and wires it up as a
remote coding agent (Codex, Claude Code, or both), then hands it to the tools the user
already works in. Tagline: **As simple as it gets to put Claude or Codex on a remote
machine.**

Renting a server takes a minute. Making a coding agent *live* on one is a pile of chores,
individually trivial, collectively tedious, and repeated for every machine:

- A host block in `~/.ssh/config`. It cannot be behind an `Include`, because the Codex app
  parses that file with a library that never expands them, and a hidden host gives no error.
- Installing the CLI, authenticating, and getting past a first-run wizard that blocks
  forever under a service manager.
- Claude Code needs its *own* login. A copied credential's refresh token is single-use, so
  two installs invalidate each other.
- Keeping it alive across a reboot, which means systemd units rather than a terminal.
- MCP servers and projects stay on the Mac. A clone leaves the gitignored `.env` behind, so
  the project arrives looking complete and does not run.

## Positioning

One button to a working machine. A cloud is treated as data (OpenTofu HCL plus the
environment its credentials map onto), so the provider catalogue is a JSON file fetched at
runtime rather than code shipped in a release. There is no service in the middle and no
account to create.

## Operating Context

- Lives in the menu bar, one click from whatever the user was doing; not in the Dock.
- Works beside the Codex desktop app, Claude on the web and phone, a terminal, and SSH.
- Agents drive it through an MCP server; everything is also scriptable as `codex-remote`.

## Capabilities and Constraints

- Hetzner, AWS, DigitalOcean, Linode, Vultr and Scaleway through bundled OpenTofu; boat
  through its API with a browser sign-in; any existing machine over SSH.
- Pause and resume on Hetzner, AWS, DigitalOcean and boat. Not yet on Linode, Vultr or
  Scaleway.
- Claude Code runs as a non-root `claude` account with its own login.
- Rows show live CPU, memory and running sessions. Idle means safe to pause.
- `codex-remote push` clones or copies a project and carries the untracked `.env` files.
- MCP: reading is always on, changing is opt-in, destroying is a separate switch. It works
  with the app open or closed.
- Everything installed is a systemd unit enabled at boot.
- macOS 15 or later, Apple silicon or Intel. MIT, open source.

## Brand Commitments

- Name: Codex Remote.
- **Not affiliated with OpenAI or Anthropic**, visibly stated on the site. "Codex",
  "ChatGPT", "Claude" and "Claude Code" only say what it works with.
- Honest about rough edges rather than polished over them.

## Evidence on Hand

- Setup time: about four minutes on Hetzner; 35 seconds on boat in one live run on
  2026-12-22.
- 244 tests. Published builds are signed and notarised by Apple.
- Real app captures with sample data in `site/img/`; app icon at `site/img/app-icon.png`.
- Launch video and graphics in `launch/product-hunt/`.
- No customers, testimonials, usage numbers or benchmarks exist. Never invent them.

## Product Principles

1. One action beats a guide. If a step can be done for the user, do it.
2. Say what it costs and what it destroys before the button, not after.
3. The user's cloud, keys and code stay theirs; nothing sits in between.
4. State what does not work yet as plainly as what does.
5. The install command, `brew install --cask pandelisz/tap/codex-remote`, is the primary
   action on every public page.

## Accessibility & Inclusion

Status is never carried by colour alone. Motion respects Reduce Motion. The site must be
usable without JavaScript, including the install command and download link.
