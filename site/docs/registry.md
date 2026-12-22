<!-- Copied from docs/registry.md by Scripts/sync-site-docs.sh. Edit the repo, not this. -->

# The provider registry

The registry is the list of clouds in one JSON file. It is compiled from the folders in
[`providers/`](https://github.com/PandelisZ/codex-remote/tree/main/providers), built into the app,
and published at <https://codexremote.io/registry.json>. The app checks that address when it
starts, so a new cloud reaches everyone without an update.

You can also host your own and enter its address in **Settings → Advanced → Provider registry**.

To add a cloud to the official list, see
[CONTRIBUTING.md](https://github.com/PandelisZ/codex-remote/blob/main/CONTRIBUTING.md#add-a-cloud).
You should not need to write this file by hand.

## What you are trusting

A registry supplies HCL that OpenTofu runs on your Mac with the cloud credentials you connect to
it. Codex Remote refuses HCL that runs commands, reads your files or uses another provider
([the full list](adding-a-provider.md#what-is-refused)). It cannot judge what the HCL creates in
your cloud account, and OpenTofu downloads and runs the provider plugin the registry names. Only
use a registry you trust.

- Changing the address is something you do on purpose. The app shows what it found first.
- A registry can add clouds but never replace a built-in one, so credentials you saved for
  Hetzner keep going to the version that was reviewed. Give your variant its own `id`.
- If a fetch fails or the file is not valid, the last good copy keeps working, however old.
- You cannot switch away from a registry while an account still uses one of its clouds.

## Format

```jsonc
{
  "formatVersion": 1,
  "name": "My providers",
  "homepage": "https://github.com/me/my-registry",   // optional
  "providers": [ /* entries */ ]
}
```

An entry has the fields of `provider.json`
([reference](adding-a-provider.md#providerjson)), with the other files folded in:

| Field | From |
|---|---|
| `machineHCL` | `machine.tf` |
| `catalogHCL` | `catalog.tf` |
| `logo` | `logo.svg` and `logoColor`, as `{ "color", "viewBox", "path" }` |

A `formatVersion` newer than the app understands is refused as a whole. An entry whose `type` the
app does not know is skipped, and the others still work.

## Inline or remote HCL

A bare string is inline HCL, which keeps a small provider readable in one file:

```jsonc
"machineHCL": "resource \"hcloud_server\" \"machine\" { ... }"
```

Anything real is easier to read, diff and reuse as its own `.tf` file, so a source can
instead be a URL — and then it **must** carry a SHA-256:

```jsonc
"machineHCL": {
  "url": "https://raw.githubusercontent.com/me/registry/main/aws/main.tf",
  "sha256": "9f2c…64 hex chars"
}
```

The hash is not bureaucracy. This HCL runs against your cloud credentials. Without a hash,
whoever serves that URL — or whoever takes over that domain in two years — can change what
gets applied, silently, long after the registry was reviewed. The hash pins the file to the
bytes that were reviewed, which is what makes it safe for a registry to point at a file it
does not itself host. A remote source with no `sha256`, or a malformed one, is refused.

Generate it with:

```bash
shasum -a 256 main.tf
```

## Hosting your own

Fork the repository, or copy its `providers` folder into a checkout. Keep the folders you want,
run `swift run codex-remote provider build`, and put the resulting `site/registry.json` anywhere
that serves files over HTTPS.
