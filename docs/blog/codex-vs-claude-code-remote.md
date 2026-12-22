# Codex vs Claude Code: which works better on a remote machine?

If you want to start work from your phone on a Linux server, Claude Code is the simpler choice. If you live in the Codex desktop app and want its projects to run on a bigger machine, Codex is. The two connect in opposite directions, and nearly every other difference follows from that.

This is not a comparison of which one writes better code. Plenty of people argue about that. This is about what happens when the agent is not on your laptop. We make an app that sets up both, so we have no favourite.

## The difference in one table

| | Codex | Claude Code |
|---|---|---|
| Who connects | Your Mac connects to the server over SSH | The server connects out to Anthropic |
| Where you see it | Codex in the ChatGPT desktop app | claude.ai/code and the Claude app |
| Port to open | SSH | None for Claude itself |
| Phone, with a Linux server | Experimental | Supported |
| Your Mac can be off | Not with an SSH connection | Yes |
| Signing in on the server | Device code, or copy your login file | Must sign in on the server itself |
| Paid with | ChatGPT plan or API key | Claude plan. No API key for Remote Control |

## Codex: your Mac reaches in

You add the server to `~/.ssh/config`, install Codex on it, and enable it under **Settings → Connections**. The app starts Codex on the server through SSH. Chats then read, run and change files over there.

This suits work you steer from your desk. You can also hand a chat from your Mac to the server and back, together with its Git changes.

The weak spot is the phone. OpenAI documents phone access for Macs and Windows PCs that run its desktop app. The Codex command line has a `remote-control` command that works on Linux, but it is marked experimental. Details are in [Codex remote control](codex-remote-control.md).

## Claude Code: the server reaches out

You run `claude remote-control` on the server. It contacts Anthropic, and the machine appears in the Claude app and at claude.ai/code. Your laptop is not involved, so it can be closed.

This suits work you start and leave. One server can run many sessions at once.

The weak spots are sign-in and staying alive. You cannot copy the login from your Mac, and the process has to run as a service or it is gone after a restart. Our [VPS guide](../guides/claude-code-on-a-server.md) covers both.

## Choose by what you do

- **You start tasks from your phone:** Claude Code.
- **You want the desktop app with a stronger machine behind it:** Codex.
- **The server must have no open ports at all:** Claude Code, once it is set up.
- **You only have an API key:** Codex. Claude's Remote Control needs a plan.
- **You pay for both:** use both. They run on the same server without getting in each other's way.

## Running both

Nothing stops one machine from having both. Give it enough memory: 4 GB is the minimum for Claude Code alone. Do not let both edit the same folder at once. Use a [git worktree](claude-code-worktrees.md) for each.

[Codex Remote](https://codexremote.io/) installs either or both on a server in your own cloud account. It is free and open source. How it connects each one is written down in [the docs](../agents.md).

## Sources

- [Remote connections, Codex documentation](https://learn.chatgpt.com/docs/remote-connections)
- [Authentication, Codex documentation](https://learn.chatgpt.com/docs/auth)
- [Remote Control, Claude Code documentation](https://code.claude.com/docs/en/remote-control)
