# Claude Code sandbox, container or separate machine?

Claude Code's built-in sandbox limits its shell commands: by default they can only write to your project folder and a temporary folder. It is good at catching mistakes. Anthropic says plainly that it is not a security boundary. To let Claude work with no permission questions, use a container or a separate machine.

## Turn on the built-in sandbox

In Claude Code, run:

```
/sandbox
```

On a Mac it works right away. On Linux, install two packages first:

```bash
sudo apt install -y bubblewrap socat
```

With it on, a command that tries to write to your home folder fails. A command that contacts a site you have not allowed can make Claude ask first.

## What it leaves open

- **Reading.** Commands can still read most of your files, including many saved passwords and keys, unless you block them.
- **Claude's own tools.** Reading and editing files directly does not go through the sandbox. Permission rules cover those.
- **MCP servers and hooks.** They run outside it, with the same access you have.
- **A way out.** Claude can ask to run a command again without the sandbox. In some modes that is approved without asking you.

## About --dangerously-skip-permissions

This flag stops nearly all the questions. Claude runs commands, edits files and uses the network without waiting for you. A few of the most destructive deletions are still stopped.

The name is fair. With no questions, the only limit is what the machine lets Claude reach. Anthropic's advice is to use the flag only inside a container, a virtual machine or its sandbox runtime. Claude refuses to start with it as root.

If you only want fewer questions, look at auto mode first. It has a second check that reviews actions before they run.

## Pick one

| Option | What is contained | Choose it when |
|---|---|---|
| Built-in sandbox | Shell commands | You work at your own computer and want fewer accidents |
| Sandbox runtime | All of Claude Code | You want more, without Docker. It is still a preview |
| Container | All of Claude Code | Your project already runs in Docker |
| Separate machine | A whole operating system | Claude works for hours alone, or needs Docker itself |

## Why a separate machine is easier to reason about

On your laptop, the question is what Claude might reach: your SSH keys, your browser, every other project. On a server that holds one project, the answer is short. If something goes wrong, you delete the server.

It is not magic. Three things still matter:

1. **Claude can use whatever you put there.** If the `.env` file has a production password, Claude has it. Use test credentials.
2. **It can still send data out.** A machine with internet access can leak what it can read.
3. **It can push code.** Give the machine access to one repository, and protect your main branch.

Run Claude as a normal user there, not as root.

## Set one up

Our guide shows [Claude Code on a VPS](../guides/claude-code-on-a-server.md) step by step, with its own user account. [Codex Remote](https://codexremote.io/), our free Mac app, does the same on your own cloud account, and can delete the machine when you are done.

## Sources

- [Bash sandboxing, Claude Code documentation](https://code.claude.com/docs/en/sandboxing)
- [Choose a sandbox environment, Claude Code documentation](https://code.claude.com/docs/en/sandbox-environments)
- [Permission modes, Claude Code documentation](https://code.claude.com/docs/en/permission-modes)
