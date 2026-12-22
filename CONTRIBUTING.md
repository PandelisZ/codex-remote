# Contributing

Thanks for looking. The most useful thing you can add is **a cloud you use**, and for most clouds
that needs no Swift.

- [Add a cloud](#add-a-cloud)
- [Add something OpenTofu does not support](#add-something-opentofu-does-not-support)
- [Work on the app](#work-on-the-app)
- [Pull requests](#pull-requests)

## Set up

You need a Mac with macOS 15 or later and Xcode 26 or its command line tools.

```bash
git clone https://github.com/PandelisZ/codex-remote.git
cd codex-remote
swift build
```

There are no package dependencies.

## Add a cloud

Each cloud is a folder in [`providers/`](providers/):

```
providers/hetzner/
  provider.json   its name, what to ask for, and which sizes to offer
  machine.tf      creates one machine
  catalog.tf      optional: reads live regions, sizes and prices
  logo.svg        its logo, in one colour
```

**1. Find its OpenTofu provider** at [search.opentofu.org/providers](https://search.opentofu.org/providers).
You want the `namespace/name`, such as `hetznercloud/hcloud`.

**2. Create the folder.**

```bash
swift run codex-remote provider new exoscale --source exoscale/exoscale
```

**3. Fill in the TODOs.** `provider.json` completes as you type in most editors. In `machine.tf`,
use the provider's own docs for resource names. [`providers/vultr`](providers/vultr) is a good one
to read first. Get the logo from [simpleicons.org](https://simpleicons.org) if it is there.

**4. Check it.** You do not need an account with the cloud for this. It checks your files, then
your HCL against the cloud's real schema, and creates nothing.

```bash
swift run codex-remote provider check exoscale
```

**5. Build the list, and see it in the app.**

```bash
swift run codex-remote provider build
./Scripts/bundle.sh
CODEX_REMOTE_SHOW_IN_DOCK=1 "build/CodexRemote.app/Contents/MacOS/Codex Remote"
```

**6. Create a real machine, if you have an account.** Connect the cloud in the app, create the
smallest machine, wait for it to say it is ready, then remove it and check in the cloud's own
console that nothing is left. This costs a few cents, and it is the best evidence you can give a
reviewer. If you cannot do it, say so in the pull request and someone else can.

**7. Open a pull request** with your folder and the updated `site/registry.json`. Once it is
merged and the site has deployed, the cloud appears in everyone's app without an update.

If `site/registry.json` conflicts with someone else's change, run `provider build` again. Never
edit it by hand.

[docs/adding-a-provider.md](docs/adding-a-provider.md) covers the details: every field, prices,
extra variables, and what is refused and why.

### Keep a cloud to yourself

For a homelab or an internal cloud, build the list the same way, host the resulting
`registry.json` anywhere, and enter its address in **Settings → Advanced → Provider registry**.

## Add something OpenTofu does not support

Services with only their own API, or with a browser sign-in, are `custom` providers: the same
folder, without the `.tf` files, plus one Swift file. boat works this way.

```bash
swift run codex-remote provider new fly --type custom
```

Fill in `Sources/CodexRemoteKit/Providers/Fly/FlyProvider.swift`, where each method says what it
has to do, and add its line to
[`CustomProviders.swift`](Sources/CodexRemoteKit/Providers/CustomProviders.swift). Then continue
from step 4 above.

[`BoatProvider`](Sources/CodexRemoteKit/Providers/Boat/BoatProvider.swift) is the example to copy,
and [`BoatTests`](Tests/CodexRemoteKitTests/BoatTests.swift) shows how to test one without an
account. Custom providers contain code, so they reach people with the next app release.

## Work on the app

```bash
swift test
./Scripts/bundle.sh     # builds build/CodexRemote.app
```

`CODEX_REMOTE_SHOW_IN_DOCK=1` opens it as a normal window instead of a menu bar item. Everything
the app does is also in the command line tool: `swift run codex-remote`.

Tests describe behaviour worth protecting, usually because it broke once. Name the failure rather
than the function: `testAnUnsampledMachineNeverClaimsToBeIdle` tells the next person why the
branch exists. In comments, explain the decision rather than the mechanism.

### Things that will surprise you

- Codex finds a machine by reading concrete host aliases from `~/.ssh/config`. It does not expand
  `Include`, so entries have to be written into the file itself.
- The Codex desktop app rewrites its state file from memory, so edits made while it is open are
  lost. `CodexAppRegistrar` refuses to write rather than pretend it worked.
- Claude Code needs its own login on each machine. A copied one signs both out, because its
  refresh token works once.
- macOS ships openrsync, which rejects `--info`, `--partial` and most long options.
- The app keeps the machine list in memory, so commands that change it need the runtime lock.

## Pull requests

Small and focused is easiest to review. Say what you tested and how, and say so plainly if you
could not test against a real machine.

Bugs and ideas: <https://github.com/PandelisZ/codex-remote/issues>.

## Licence

MIT. By contributing you agree your work ships under it.
