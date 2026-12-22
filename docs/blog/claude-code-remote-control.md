# Claude Code Remote Control: set it up, use it from your phone, fix it

Remote Control lets you drive a Claude Code session from claude.ai/code or the Claude app on your phone, while the work happens on your own computer. Run `claude remote-control` in a project folder, leave it running, then open the **Code** tab in the Claude app and pick that computer. You need a paid Claude plan. An API key will not work.

## Turn it on

There are three ways in, and they behave differently.

| Command | What you get | Good for |
|---|---|---|
| `claude remote-control` | A server that waits for you and runs many sessions, 32 at most by default | Starting work from your phone |
| `claude --remote-control` | One normal terminal session that you can also reach remotely | Working at the desk, then walking away |
| `/remote-control` | The same, switched on inside a session you already have open | Realising halfway through that you have to leave |

The first time, Claude asks you to confirm that you want Remote Control. In a folder it has not seen before, it also asks whether you trust it.

If you want to start new sessions from your phone, use the first one. The other two only share the session that is already open.

## Connect from your phone

1. Install the Claude app and sign in with the same account. Running `/mobile` inside Claude Code shows a QR code for it.
2. Open the **Code** tab.
3. Tap your computer in the **Devices** list and choose the folder.
4. Send a message.

You can also scan a code instead. While `claude remote-control` is running, press the space bar to show it.

From the phone you can approve permission requests, attach photos and files, change the model, and see the diff. A few commands, such as `/plugin` and `/resume`, only work in the terminal.

## What keeps running, and what stops

Remote Control is a window onto your computer. It is not a copy of your session in the cloud. That explains most surprises:

- **Your computer sleeps.** Work stops. Claude reconnects when the computer wakes.
- **You close the terminal.** The session goes offline.
- **The network is down for about ten minutes.** The `claude remote-control` server gives up and exits. You have to start it again.
- **You need no open ports.** Claude only makes outgoing HTTPS requests.

So Remote Control on a laptop is only as available as the laptop. To close the lid and keep going, the session has to live on a machine that stays on. Our guide covers [Claude Code on a VPS](../guides/claude-code-on-a-server.md), including the service that restarts it.

## Remote Control or Claude Code on the web?

Both appear at claude.ai/code, which makes them easy to confuse.

| | Remote Control | Cloud session |
|---|---|---|
| Where it runs | Your computer or server | A machine hosted by Anthropic |
| Your files, tools and MCP servers | All there | Only what you set up for it |
| Your computer must be on | Yes | No |

Choose a cloud session for a self-contained task in a GitHub repository. Choose Remote Control when the work needs your `.env` files, your database or your tools.

## When it does not work

**"Remote Control requires a claude.ai subscription".** You are signed out, or an API key is taking over. Run `claude auth login`. If the message names `ANTHROPIC_API_KEY`, remove it from your shell or settings file.

**"Remote Control requires a full-scope login token".** You signed in with a token from `claude setup-token`. Those cannot use Remote Control. Remove `CLAUDE_CODE_OAUTH_TOKEN` and run `claude auth login`.

**"Remote Control isn't enabled for this account".** This is often old account data after a plan change. Run `claude auth logout`, then `claude auth login`.

**"Only available when using Claude via api.anthropic.com".** You are using Bedrock, Google Cloud, Foundry or a custom `ANTHROPIC_BASE_URL`. Remote Control does not support those.

**"Disabled by your organization's policy".** On Team and Enterprise plans, an owner has to switch it on first.

For anything else, `claude doctor` shows which check failed.

## Keep it on without keeping your laptop on

[Codex Remote](https://codexremote.io/) is our free Mac app. It creates a server on your own cloud account, installs Claude Code, and runs Remote Control as a service, so it comes back after a crash or a restart. The machine then shows up in your Claude app like any other computer.

## Sources

- [Remote Control, Claude Code documentation](https://code.claude.com/docs/en/remote-control)
