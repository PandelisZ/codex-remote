# Providers

One folder per place Codex Remote can run a machine. To add one, see
[CONTRIBUTING.md](../CONTRIBUTING.md#add-a-cloud).

| Folder | Runs through |
|---|---|
| `aws`, `digitalocean`, `hetzner` | OpenTofu, plus a Swift client for pause, resume and live prices |
| `linode`, `scaleway`, `vultr` | OpenTofu |
| `boat`, `existing-host` | Their own Swift client |

`_template` and `_template-custom` are what `provider new` copies. `schema.json` gives your editor
completion and checks while you write `provider.json`.

Logos are their owners' trademarks. Most shapes come from [Simple Icons](https://simpleicons.org).
