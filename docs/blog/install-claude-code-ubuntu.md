# How to install Claude Code on Ubuntu

On Ubuntu 20.04 or later, run Anthropic's installer as your normal user, without `sudo`:

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

Open a new terminal, run `claude --version` to check it, then run `claude` in your project folder and sign in. You do not need Node.js. The steps are the same on Ubuntu Desktop, Ubuntu Server and WSL.

## Before you start

- Ubuntu 20.04 or later. Debian 10 or later works too.
- 4 GB of memory or more.
- An Intel, AMD or ARM processor, 64-bit.
- A paid Claude plan or an API account.

A new server may not have `curl` or Git yet:

```bash
sudo apt update
sudo apt install -y curl git
```

## Install and check

1. Run the installer above. It shows no progress while it downloads, so give it a moment.
2. Open a new terminal. This matters, because the old one does not know about the new command.
3. Run `claude --version`. A version number means it worked.

## Sign in

```bash
cd ~/my-project
claude
```

On a desktop, your browser opens. On a server there is no browser, so Claude prints a link. Open it on your own computer, sign in, and paste the code back into the terminal.

## Fix the usual problems

**"claude: command not found".** Open a new terminal first. If that does not help, the install folder is not on your path. Add it:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

**The installer prints "syntax error near unexpected token '<'".** You received a web page instead of the script. A proxy, a firewall or an unsupported region can cause it. Open the installer's address in a browser to see what comes back.

**You installed it with sudo.** Then it belongs to root, and your own user cannot find it. Run the installer again as your normal user.

**"--dangerously-skip-permissions cannot be used with root".** Claude refuses that flag for root. Make a normal user:

```bash
sudo adduser --disabled-password --gecos "" claude
sudo su - claude
```

**It stops or feels slow on a small server.** Check memory with `free -h`. Below 4 GB you are under Anthropic's stated minimum.

## Updates

This installation updates itself in the background. Anthropic also has an `apt` package, if you want updates to go through your package manager.

## Ubuntu server: what to do next

Claude now works for as long as you are connected. Two things make a server more useful:

- **Keep a session alive** after you disconnect. See [Claude Code over SSH with tmux](claude-code-ssh-tmux.md).
- **Reach it from your phone** and have it start with the server. See [Claude Code on a VPS](../guides/claude-code-on-a-server.md).

If you do not have the server yet and use a Mac, [Codex Remote](https://codexremote.io/) can do all of it. It is our free app. It creates the server on your own cloud account, installs Claude Code and sets up the service.

## Sources

- [Set up Claude Code, Claude Code documentation](https://code.claude.com/docs/en/setup)
- [Permission modes, Claude Code documentation](https://code.claude.com/docs/en/permission-modes)
