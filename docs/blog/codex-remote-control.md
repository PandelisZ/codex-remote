# Codex remote control: use Codex from your phone, a Mac or a server

To control Codex from your phone, open the ChatGPT desktop app on your Mac or Windows PC and go to **Settings → Connections → Control this Mac or PC**. Choose **Set up**, scan the QR code with your phone, and confirm. Your computer then appears under **Codex** in the ChatGPT app. It has to stay awake and online.

## Three things with nearly the same name

| Name | What it does | Runs on |
|---|---|---|
| Remote control, in the ChatGPT app | Your phone controls Codex on your computer | macOS and Windows |
| SSH connection | The desktop app works on another machine | Any server you can reach with SSH |
| `codex remote-control` | Makes a machine without the desktop app available | Command line, experimental |

There is a fourth. **Codex Remote**, the app on this website, is an independent Mac app that creates servers for Codex and Claude Code. OpenAI does not make it.

## Set up your phone

1. Update the ChatGPT app on both devices.
2. On the computer, open **Settings → Connections → Control this Mac or PC** and choose **Set up** or **Add**.
3. Scan the QR code with your phone.
4. Confirm that both use the same account and workspace. Finish any extra sign-in step.
5. On the phone, open **Codex**. Older versions of the app call it **Remote**.

Each phone is paired with each computer separately. You cannot start this from the Codex command line or an editor extension.

## Use a server instead of your computer

Your computer is the weak point. If it sleeps or closes the app, remote access stops. A server does not sleep.

The documented way is SSH. You add the server to the desktop app and pick a folder there. Our guide has the steps: [Codex on a remote server](../guides/codex-on-a-remote-server.md). The connection starts from your desktop app, though, so your Mac is still part of it.

## Try it on Linux without the desktop app

The Codex command line can make a server available by itself:

```bash
codex remote-control start
codex remote-control pair
```

The second command prints a code that works for a short time. In the desktop app, enter it under **Settings → Connections → Control other devices**.

Know what you are getting. The command is marked experimental. OpenAI's guide only lists macOS and Windows computers, so this can change without notice. It also does not start again by itself when the server restarts.

> Anyone who pairs a device can run commands on that machine. Treat the code like a password.

## When it does not connect

- **The computer is missing on your phone.** Check that the desktop app is open, that other devices are allowed to connect, and that both use the same account and workspace.
- **It worked months ago.** Pairings not used since 8 June 2026 have to be made again.
- **It stopped after you signed out.** Signing out turns remote control off. Turn it on again. The pairing is still there.
- **It drops in the middle of a task.** The computer probably went to sleep. There is a setting to keep it awake.
- **It is a work account.** An administrator may have to allow it.

## The short way to a server

[Codex Remote](https://codexremote.io/) creates a server on your own cloud account, installs Codex and adds the SSH connection. It can also turn on the experimental remote control, make it start with the server, and show you the pairing code. It is free and open source.

If your phone is the main reason, compare [Codex and Claude Code on a remote machine](codex-vs-claude-code-remote.md) first.

## Sources

- [Codex on mobile, Codex documentation](https://learn.chatgpt.com/docs/remote)
- [Remote connections, Codex documentation](https://learn.chatgpt.com/docs/remote-connections)
