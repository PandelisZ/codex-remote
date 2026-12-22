# Claude Code over SSH: keep it running with tmux

To use Claude Code on another machine, connect with SSH and start `claude` inside `tmux`. The tmux session belongs to the server, so Claude keeps working when your connection drops. When you connect again, run `tmux attach` and you are back where you were.

## The short version

```bash
ssh you@your-server
tmux new -s claude
cd ~/work/my-project
claude
```

To leave Claude running, press `Ctrl-b`, let go, then press `d`. Now you can close the terminal or the laptop.

To come back:

```bash
ssh you@your-server
tmux attach -t claude
```

One line does both. It attaches if the session exists and creates it if not:

```bash
ssh -t you@your-server 'tmux new -A -s claude'
```

## Why Claude stops without it

A program you start over SSH belongs to that connection. When the connection ends, the program usually ends too. Closing the lid, changing Wi-Fi or a train tunnel is enough. Inside tmux, the program belongs to tmux, which stays on the server.

## Sign in from a server with no browser

Claude prints a sign-in link when it cannot open a browser. Open the link on your own computer, sign in, and paste the code back into the terminal.

Do not copy the login file from your Mac. It seems to work at first. But each renewal can only be used once, so sooner or later one of the two machines is signed out.

## Make tmux easier to live with

Put this in `~/.tmux.conf` on the server:

```
set -g mouse on
set -g history-limit 50000
```

The first line lets you scroll with the mouse or trackpad. The second keeps more of the output. For a second window in the same session, press `Ctrl-b`, then `c`. Press `Ctrl-b`, then `n`, to move between them.

## What tmux does not do

| What happens | tmux | A service |
|---|---|---|
| Your connection drops | Keeps running | Keeps running |
| Claude crashes or exits | Stays stopped | Starts again |
| The server restarts | Gone | Starts again |
| You want to use it from your phone | Needs an SSH app | Works in the Claude app, with Remote Control |

tmux is right when you want a terminal and will start the work yourself. If the machine should be ready whenever you are, run Claude's Remote Control as a service. Our [VPS guide](../guides/claude-code-on-a-server.md) has the full file for it.

You can also have both. Start `claude --remote-control` inside tmux, and the same session is in your terminal and on your phone.

## A shorter address

Add the server to `~/.ssh/config` on your Mac:

```
Host devbox
    HostName 203.0.113.24
    User claude
    IdentityFile ~/.ssh/id_ed25519
    ServerAliveInterval 30
```

Now `ssh devbox` is enough. The last line sends a small message every 30 seconds, which stops many routers from closing a quiet connection. The Codex app reads the same file, so this entry also works for [Codex over SSH](../guides/codex-on-a-remote-server.md).

## Or skip the setup

[Codex Remote](https://codexremote.io/) is our free Mac app. It creates the server on your own cloud account, adds the SSH entry, and runs Claude Code as a service. You can still SSH in and use tmux.

## Sources

- [Remote Control limitations, Claude Code documentation](https://code.claude.com/docs/en/remote-control)
- [tmux, Getting Started](https://github.com/tmux/tmux/wiki/Getting-Started)
