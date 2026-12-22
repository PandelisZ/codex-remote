# How to run Claude Code on a VPS

To keep Claude Code running when your laptop is closed, run it on a VPS, which is a rented server, with **Remote Control**. The server connects out to Anthropic, and your sessions appear at claude.ai/code and in the Claude app on your phone. You need a Linux server with at least 4 GB of memory, a paid Claude plan, and a service that starts Claude again after a reboot.

You can set that up by hand in the steps below, or have [Codex Remote](https://codexremote.io/) do it from your Mac.

## What you need

- **A server.** Ubuntu 20.04 or later, or Debian 10 or later, with 4 GB of memory or more. Any cloud works, including Hetzner, AWS and DigitalOcean.
- **A Claude plan with Remote Control.** Anthropic includes it in its Pro, Max, Ultra, Team and Enterprise plans. An API key is not enough. On Team and Enterprise, an owner has to switch it on first.
- **No open ports for Claude.** It dials out, so the server only needs SSH for you.

## Set it up by hand

These steps are for a new Ubuntu server you can reach as root.

**1. Give Claude its own account.** It keeps the agent's files and login separate from root.

```bash
adduser --disabled-password --gecos "" claude
su - claude
```

**2. Install Claude Code.** This is Anthropic's own installer.

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

**3. Sign in, and trust your project folder.** Start Claude once in the folder you will work in. Open the link it prints on your own computer, answer its first-run questions, then leave with `/exit`. Next, start Remote Control once and answer its question too. Skip either one and the service in the next step waits forever for answers nobody can give.

```bash
mkdir -p ~/work && cd ~/work
~/.local/bin/claude
~/.local/bin/claude remote-control
```

When it shows an address, it works. Stop it with `Ctrl-C`.

**4. Run it as a service.** Go back to root with `exit`, and save this as `/etc/systemd/system/claude-remote.service`. The `script` command gives Claude the terminal it expects.

```ini
[Unit]
Description=Claude Code Remote Control
After=network-online.target
Wants=network-online.target

[Service]
User=claude
WorkingDirectory=/home/claude/work
Environment=HOME=/home/claude
Environment=TERM=xterm-256color
Environment=PATH=/home/claude/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/usr/bin/script -qfec "/home/claude/.local/bin/claude remote-control --name my-server" /dev/null
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

**5. Start it now and at every boot.**

```bash
systemctl daemon-reload
systemctl enable --now claude-remote
```

Open claude.ai/code. Your server should be there, ready for a new session.

## Mistakes that cost an evening

- **Copying your Mac's login to the server.** It works at first. Then one of the two renews the login, and the other is signed out, because each renewal can only be used once. Sign in on the server itself.
- **Leaving it in an SSH window.** The process ends with the connection. `tmux` survives that, but not a reboot. A service survives both.
- **Running the server without a restart rule.** After about ten minutes without a network, `claude remote-control` gives up and exits. `Restart=always` in the file above starts it again.
- **Cloning a project and expecting it to run.** Git leaves `.env` behind on purpose. Copy it separately.
- **Copying `node_modules` from a Mac.** Its native parts are built for macOS. Install again on the server.

## Common questions

**How big should the VPS be?** Anthropic asks for at least 4 GB of memory. Your own builds and tests come on top of that, so size it for them.

**Can I start new sessions from my phone?** Yes. Open the Code tab in the Claude app, choose the server, then choose the folder. [More about Remote Control](../blog/claude-code-remote-control.md).

**Can it run several sessions at once?** Yes, 32 by default. They share one folder unless you add `--spawn worktree`. See [Claude Code worktrees](../blog/claude-code-worktrees.md).

**Is `tmux` enough?** It is if you only work in a terminal. See [Claude Code over SSH with tmux](../blog/claude-code-ssh-tmux.md).

**Can I use an API key?** Not with Remote Control. It needs a Claude plan.

## Or let Codex Remote do it

[Codex Remote](https://codexremote.io/) is a free, open-source Mac app. It creates the server on your own cloud account, installs Claude Code under its own account, answers the first-run questions and runs it as a service. You approve one sign-in in your browser. It can also [send your project](../projects.md) with its `.env` files, and pause the server on clouds that support it.

```bash
brew install --cask pandelisz/tap/codex-remote
```

It needs an Apple silicon Mac with macOS 15 or later. It is not affiliated with Anthropic.

## Sources

- [Remote Control, Claude Code documentation](https://code.claude.com/docs/en/remote-control)
- [Set up Claude Code, Claude Code documentation](https://code.claude.com/docs/en/setup)
