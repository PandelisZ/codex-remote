<!-- Copied from docs/adding-a-provider.md by Scripts/sync-site-docs.sh. Edit the repo, not this. -->

# Adding a provider

[CONTRIBUTING.md](../CONTRIBUTING.md#add-a-cloud) has the steps. This is the reference behind them.

## Types

`type` in `provider.json` says what does the work.

| Type | What you write | Reaches people |
|---|---|---|
| `opentofu` | `machine.tf`, and optionally `catalog.tf` | When the site deploys |
| `custom` | A Swift client | With the next app release |

Use `opentofu` whenever the cloud has an OpenTofu provider. An app that meets a type or a custom
provider it does not have skips that one and keeps the rest.

To add a third type, add a case to `ProviderType` and answer it in
`ProviderRegistry.descriptor(for:)`.

## provider.json

[`providers/schema.json`](https://github.com/PandelisZ/codex-remote/blob/main/providers/schema.json)
describes every field. The ones that need more than a description:

**`id`** is the folder name. Every machine remembers it, so it can never change.

**`credentials`** becomes the connect form. Write `help` for someone who has never opened the
cloud's console: where to click, and which permissions to tick. A secret goes to the keychain.

**`environment`** is only needed when a credential has to go somewhere other than its own
`environmentVariable`. Values are templates:

| Template | Becomes |
|---|---|
| `{{secret.token}}` | the secret credential with key `token` |
| `{{field.projectID}}` | the non-secret credential with key `projectID` |
| `{{request.region}}` | `name`, `region`, `size` or `image` of the machine being made |
| `{{random}}` | 48 random characters, new for each machine |

Credentials always travel in the environment. That keeps them out of the generated files and out
of OpenTofu's state. If the provider insists on one in its own block, as Vultr does, declare it as
a variable in `machine.tf` and pass it as `TF_VAR_<name>`.

**`fallback`** fills the New Machine form when there is no `catalog.tf` or it cannot be read. List
a few good choices rather than everything. Leave a price out rather than guess.

## machine.tf

It is given `var.name`, `var.region`, `var.size`, `var.image`, `var.ssh_public_key`,
`var.user_data` and `var.tags`. Do not declare those. You can declare others: give each a default,
or a value in `variables`.

It has to output `instance_id`, `instance_name`, `public_ipv4`, `public_ipv6`, `private_ipv4` and
`state`. Use `""` for one the cloud does not have.

It has to:

- create one Debian or Ubuntu machine with `systemd` and outbound internet access
- let `var.ssh_public_key` log in, as root or as a user with password-free `sudo` (set `sshUser`)
- let SSH through the firewall, if the cloud blocks it by default, as EC2 does
- ignore later changes to the image and user data, or a new image would rebuild the machine:

```hcl
lifecycle {
  ignore_changes = [image, user_data]
}
```

## catalog.tf

Data sources and outputs only. The names are fixed, so there is nothing to map. Do unit
conversions here. [`providers/linode/catalog.tf`](https://github.com/PandelisZ/codex-remote/blob/main/providers/linode/catalog.tf)
is a complete example.

| Output | Each item has |
|---|---|
| `regions` | `id`, `label`, `country` |
| `sizes` | `id`, `label`, `vcpus`, `memory_gb`, `disk_gb`, `monthly_price`, `currency`, `regions`, `architecture` |
| `images` | `id`, `label`, `architecture` |

Only `id` is required, plus `vcpus` and `memory_gb` for sizes. A list you leave out keeps the
fallback's.

## What is refused

OpenTofu runs on the user's Mac with their cloud credentials, so `provider check` and the app both
refuse HCL that does more than describe a machine:

- `provisioner`, which runs commands on the Mac
- `file()`, `templatefile()` and the other functions that read its files
- `module`, `terraform` and `provider` blocks
- resources from any other OpenTofu provider, such as `null_resource` or `external`
- `/* */` comments, which make the rest hard to check

They also refuse an unpinned provider version, so a machine built today matches one built next
month, and an `id` that belongs to a built-in cloud.

These checks do not make a stranger's registry safe. It still decides what is created in your
cloud account, and OpenTofu downloads and runs the provider plugin it names.

## Pause and resume

OpenTofu describes what should exist, not whether it is switched on. A cloud gets a pause switch
and live prices only if the app also has a Swift client for it, listed under `nativeClients` in
[`ProviderRegistry.swift`](https://github.com/PandelisZ/codex-remote/blob/main/Sources/CodexRemoteKit/Providers/ProviderRegistry.swift).
Hetzner, DigitalOcean and AWS have one. It is a good second contribution.

## Custom providers

A custom provider is a `ComputeProvider`. The template explains each method. Three things matter
most, because they involve someone's money and data:

- `listInstances` returns only machines Codex Remote made. Label them when you create them.
- `destroyInstance` succeeds if the machine is already gone, and leaves nothing that bills.
- `power(.off)` keeps the disk, or throws `ProviderError.unsupported`.

For a browser sign-in, create the `CustomProvider` with a `ProviderSignIn` and leave `credentials`
empty. The app and the command line then show a sign-in button in place of the form.
