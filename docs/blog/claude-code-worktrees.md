# Claude Code worktrees: run several sessions without collisions

A git worktree is a second working folder for the same repository, on its own branch. Start Claude Code in one with `claude --worktree fix-login`. Each session then edits its own copy of the files, so one can build a feature while another fixes a bug.

## Start two sessions

Run `claude` once in the repository first and accept the trust question. Then open two terminals:

```bash
claude --worktree fix-login
```

```bash
claude --worktree new-dashboard
```

Claude creates each folder under `.claude/worktrees/`, on a branch named `worktree-fix-login` or `worktree-new-dashboard`. The short form is `-w`. Leave the name out and Claude makes one up.

Add this line to `.gitignore`, so the folders do not show up as new files:

```
.claude/worktrees/
```

## Bring your .env files along

This is the step people miss. A worktree is a fresh checkout, so anything Git ignores is missing: no `.env`, no local settings. The app will not start, and the error rarely says why.

Put a file named `.worktreeinclude` in the root of the project and list what to copy:

```
.env
.env.local
config/secrets.json
```

It uses the same patterns as `.gitignore`. Only files that Git ignores are copied. Dependencies are not worth copying, so ask Claude to install them in the new folder.

## What the worktrees still share

Separate folders do not mean separate everything.

- **Ports.** Two development servers cannot both use port 3000. Give each session its own.
- **Databases.** Both sessions point at the same one unless you change the `.env` file. A migration in one breaks the other.
- **Memory and processor.** Two test suites and two builds run at once, on one computer.
- **Permission rules.** Choosing "don't ask again" in one worktree applies to the others too.

Claude Code blocks direct edits to your main folder from a worktree session. It is a guard against mistakes. A script can still write there.

## Finish and clean up

When you leave the session, Claude looks for changes and new commits. If there are any, it asks whether to keep the worktree. If there are none and the session has no name, it removes the folder and the branch.

> Files that Git ignores do not count as changes. If you edited a `.env` inside the worktree, copy it out before you leave.

To see and remove worktrees yourself:

```bash
git worktree list
git worktree remove .claude/worktrees/fix-login
```

## Give every remote session its own worktree

`claude remote-control` can do this for you. Each session you start from your phone or browser gets a separate worktree:

```bash
claude remote-control --spawn worktree --capacity 4
```

Without `--spawn worktree`, sessions share one folder by default and can overwrite each other's edits. `--capacity` sets how many can run at once. More about this in [Claude Code Remote Control](claude-code-remote-control.md).

## When one computer is not enough

Worktrees solve file conflicts. They do not add memory. If three sessions make your laptop crawl, move some of them to another machine. There the ports and databases are separate too.

You can set one up yourself with our [VPS guide](../guides/claude-code-on-a-server.md). Or [Codex Remote](https://codexremote.io/), our free Mac app, creates the server on your cloud account and can [send a project](../projects.md) with its `.env` files.

## Sources

- [Run parallel sessions with worktrees, Claude Code documentation](https://code.claude.com/docs/en/worktrees)
- [git worktree, Git documentation](https://git-scm.com/docs/git-worktree)
