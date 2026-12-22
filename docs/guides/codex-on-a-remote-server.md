# How to run Codex on a remote server

The Codex app can work on another machine over SSH. It needs three things: a named host in `~/.ssh/config`, the `codex` command on the server, and Codex signed in there. Then you add the host under **Settings → Connections** and choose a folder.

You can set that up by hand in the steps below, or have [Codex Remote](https://codexremote.io/) do it from your Mac.

## Set it up by hand

**1. Name the server in your SSH config.** On your Mac, add this to `~/.ssh/config`, with your own address and key. Put it above any `Host *` block, because SSH uses the first value it finds.

```
Host devbox
    HostName 203.0.113.24
    User root
    IdentityFile ~/.ssh/id_ed25519
```

Check that `ssh devbox` connects without asking for anything.

**2. Install Codex on the server.** This is OpenAI's own installer.

```bash
curl -fsSL https://chatgpt.com/codex/install.sh | sh
```

**3. Sign in on the server.** A server has no browser, so use a device code. You may have to allow device codes in your ChatGPT settings first.

```bash
codex login --device-auth
```

**4. Check that a login shell finds it.** The app starts Codex through one.

```bash
ssh devbox 'bash -lc "codex --version"'
```

**5. Connect the app.** Open **Settings → Connections**, enable `devbox`, and choose the project folder on the server.

## When the server does not appear

- **The host is behind an `Include`.** In our testing, the Codex app did not follow `Include` lines in `~/.ssh/config`, and gave no warning. Put the block in the main file.
- **The name is a pattern.** The app skips entries such as `Host *.example.com`. It needs an exact name.
- **`codex` is not on the path.** If step 4 fails, the app cannot start it either.

## Does it keep working when my Mac sleeps?

The server stays on, but this kind of connection belongs to your Mac's Codex app. To reach the same server from your phone, Codex has a separate remote control that dials out from the server. It is experimental on Linux. Codex Remote can turn it on and give you the pairing code. [How Codex remote control works](../blog/codex-remote-control.md).

Claude Code works the other way round and always dials out. See [how to run Claude Code on a remote server](claude-code-on-a-server.md).

## Or let Codex Remote do it

[Codex Remote](https://codexremote.io/) is a free, open-source Mac app. It creates the server on your own cloud account, installs Codex, copies your Codex login and adds the SSH host in the place the app looks.

```bash
brew install --cask pandelisz/tap/codex-remote
```

It needs an Apple silicon Mac with macOS 15 or later. It is not affiliated with OpenAI.

## Sources

- [Remote connections, Codex documentation](https://learn.chatgpt.com/docs/remote-connections)
- [Codex CLI, Codex documentation](https://learn.chatgpt.com/docs/codex/cli)
- [Authentication, Codex documentation](https://learn.chatgpt.com/docs/auth)
