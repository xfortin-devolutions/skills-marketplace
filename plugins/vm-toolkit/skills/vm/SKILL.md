---
name: vm
description: "[EXPERIMENTAL] Throwaway VMs of a product's target OS (Windows 11 ARM64 on QEMU, macOS and Ubuntu Linux on tart), run from a Mac: build a repo's worktree on the Mac and test and run it in a VM that shares it live (a build in the guest is the last resort), launch the built app in the guest's desktop, take screenshots and drive it with mouse and keyboard, record a demo video with captions, apply test data, and open the VM's screen for a person (TigerVNC with a shared clipboard, else Screen Sharing). Products (RDM, Devolutions Console, …) are defined per repo: the repo's .vm/ folder, else a definition bundled with this skill. Also the one-time golden image, product VM layers (IIS, SQL Server, DVLS…), and setting up a new product. Use when the user says 'test this branch on Windows', 'test it on macOS', 'test it on Linux', 'set up the macOS VM', 'set up the Linux VM', 'build it in a VM', 'show me the app in the VM', 'set up the VM image', 'build the console layer', 'add a product to the VMs', or when an agent needs a real target OS to check a change. The same tools are an MCP server (vm_up, vm_build, vm_screenshot, …) for agents in other harnesses. The factory skill runs its loop on these VMs."
---

# VM toolkit

Throwaway VMs of the OS a product ships on, cloned per use from a read-only golden image (copy-on-write: seconds to
boot, nothing kept). The VM shares a worktree from this Mac live as `R:`, and sees every edit.

**Build on the Mac.** A target that cross-compiles (`HOST_BUILD`: RDM and the Console have one) builds on the Mac into
the shared worktree: `guest build` boots no VM, and the VM only tests and runs what the Mac built (`guest test` builds
the test project on the Mac first). A build in the guest is the **last resort**: over the share it takes 30 minutes and
more and fails on copy errors, where the Mac takes about 5. `guest build` falls back to it by itself when the Mac can't
build that worktree (an RDM commit before its cross-compile fix, no .NET 10 SDK), so check before building:
`bash $V/vmt guest <vm dir> on-host build` exits 0 when the Mac builds it. When it doesn't,
`WORKTREE=<worktree> bash <script> --check` prints why (`<script>`: the `HOST_BUILD` line of `<vm dir>/guest.conf`):
fix that on the Mac when you can (install the SDK), else ask the user before `guest build`. Run every build through
`guest build`, which picks the Mac, rather than `dotnet` or a target's `build.ps1` sent to the guest. `VM_HOST_BUILD=no`
in `~/.vm-toolkit/config.sh` (the machine owner's choice) builds everything in the guest.

**macOS guests** (a product's `macos` target, e.g. `vmt init … --product rdm --target macos`) are tart VMs, not QEMU: each
an instant APFS clone of a lean macOS image with no SDK. The Mac always builds; the guest only runs the app, from the
worktree at `/Volumes/My Shared Files/wt` (`$R` in a guest command). `guest run` takes bash there, `app key` names
Command `cmd` (`cmd-q`), and at most two macOS VMs run at once (Apple's licence). Its clipboard is shared with this
Mac's, both ways and in any viewer, from `vmt show` until the VM goes down, never before: a VM nobody opened can't read
what the person copies. Setup: [references/vm-setup-macos.md](references/vm-setup-macos.md).

**Linux guests** (a product's `linux` target: `--target linux`) are tart VMs too: each an instant APFS clone of an Ubuntu
24.04 ARM64 image with GNOME. The Mac always builds (RDM Linux and the Console are never built in the guest); the guest
runs the app and the tests, from the worktree at `/mnt/wt` (`$R`). `guest run` takes bash there. The clipboard is
shared from `vmt show` on, as on macOS; there is no two-VM limit. Setup:
[references/vm-setup-linux.md](references/vm-setup-linux.md).

`V=<skill dir>/scripts`, where `<skill dir>` is this skill's base directory (an absolute path: installed as a plugin,
apart from any repo). Run `vmt` from inside the repo, or pass `--repo <path>` first.

What a product is, and how its VM builds, tests and launches it, is its **definition**: the repo's `.vm/<product>/`, else
the one this skill bundles for the repo in `projects/<project>/` (today `devolutions-rdm`: `rdm` and `console`;
`avalonia-extensions`: `sampleapp`; RDM on Windows, macOS and Linux, the Console on Windows and Linux). Contract: [references/products.md](references/products.md).
The DPM password manager (also in the RDM repo) has launchers there instead of definitions, which start the VM,
tunnels and app and drive them from the Mac: `projects/devolutions-rdm/dpm-desktop/` (DPM desktop, `dpm-desktop-vm`)
and `projects/devolutions-rdm/dpm-extension/` (the browser extension with RDM, `dpm-vm`); each folder's README.md
says how to set up and use it.

## Pick the job

| User says | Do |
|---|---|
| "test / build this branch in a VM", "does it build on Windows" | **use a VM** below |
| "show me the VM", "let me see the app" | `bash $V/vmt show <vm dir>` (TigerVNC with the clipboard shared both ways, else Screen Sharing; this Mac only) |
| "set up the VMs", no image yet (`vmt products` says "not on this machine") | **setup** |
| "set up the macOS VM", a `macos` target with no image | walk the user through [references/vm-setup-macos.md](references/vm-setup-macos.md) |
| "set up the Linux VM", a `linux` target with no image | walk the user through [references/vm-setup-linux.md](references/vm-setup-linux.md) |
| "build / update the console layer" | **layer** |
| "add DVLS to the VMs", a path with no product (`vmt which` says "no product") | **new product** |
| "what VMs are running", a slot stuck | `bash $V/vmt list`, `bash $V/vmt gc` (frees dead VMs' slots) |
| "keep this sign-in / setup for the next VMs", "start QA from the dev's VM" | **checkpoints** |
| "which checkpoints are there", "clean up the checkpoints" | `bash $V/vmt checkpoint list`, `… rm <name>...` |
| "record a demo", "make a video of it" | **use a VM**, step 5 |
| a test needs a server, a data source or an account; "save this server / these credentials for testing" | **fixtures** |
| "clean up the VMs", "what's taking the disk", "a dashboard" | `bash $V/vmt dashboard` (start it in the background: it serves until stopped), then give the person http://vms.localhost:8766/; `vmt dashboard stop` when they're done |

## Use a VM

1. `bash $V/vmt products` (and `vmt which <changed paths>` when the repo has several): the product, its target, its
   image, and whether the image is on this machine.
2. Pick a VM folder outside the repo, one per worktree, e.g. `$(bash $V/vmt root)/mcp/<name>`: the MCP server uses
   that folder too, so either can pick the VM up.
   `bash $V/vmt init <vm dir> <worktree> --product <p>`.
3. `bash $V/vmt guest <vm dir> build [<project>] [--clean]`, `… test [--no-build] <project> [<filter>]`: the first
   guest command boots the VM (waiting for a free slot), and it powers off after `VM_IDLE_MIN` (10) idle minutes; the
   next command boots it again. `vmt up <vm dir> --keep` instead keeps it up until `vmt down`, for a person looking at
   it. A target that can build on the Mac (`vmt products` says "can build on the Mac") boots nothing for `build`,
   and this Mac needs the .NET SDK. A build that says it fell back to the guest: see **Build on the Mac** above. Exit 0 green, 1 red (the change), 3 harness error (the VM, the share, a restore: not the change; retry or say so).
   The summary prints the errors and the log's path (`<vm dir>/build.log`, `test.log`).
4. The app: `vmt guest <vm dir> app launch`, then `app wait <s>`, `app shot` (prints the PNG's path: read it),
   `app click <x> <y> [right|double]`, `app type <text>`, `app key ctrl-n tab ret`, `app scroll <x> <y> <n>`,
   `app drag <x1> <y1> <x2> <y2>` (press, move, drop: a tree's drag and drop), `app stop`. Coordinates are screenshot pixels. One command in the guest: `vmt guest <vm dir> run '<command>'`
   (PowerShell on Windows, bash on macOS and Linux).
   To show a person something (a bug, a change, a step): `app shot --highlight <x>,<y>,<w>,<h>[,<label>]` (once per
   region; `--no-dim` keeps the rest of the screen bright) also prints `highlighted <path>`, a copy with each region
   outlined a few pixels outside it (never over what it shows) and the rest dimmed; the plain shot is kept.
5. A demo video: `app record start [<max min>]` (default 10), drive the app as in step 4, then `app record stop`
   (prints the MP4's path: `<vm dir>/app/video-N.mp4`, 15 fps, twice the screen's size so text stays sharp, 3 to 4 MB a minute). Clicks are circled in it; `app caption
   '<text>' [<s>]` shows a caption from then on, until the next one (or for `<s>` seconds; `''` clears it): say what
   is being done or what to look at, one short sentence. `--highlight` (and `--no-dim`), as for `shot`, points at
   regions for as long as the caption shows, or until the next click (the screen changes); `''` with a highlight points
   without words. A demo is narrated: give every step's `caption` `--say '<speech>'`, unless the person asked for a
   silent video (captions only); a video they didn't ask to be silent and that has no voice is the wrong video. A
   voice speaks it from then on, and `caption` returns just before it
   ends, so make the next command the step it announces (the click lands on its last words). Write it for the ear,
   as a person demoing would say it, not the caption read out: first person, contractions, one or two short
   sentences per step ("Let's go with the fastest one, and just hit Connect."); commas and an ellipsis are pauses;
   spell out what isn't said as written ("R-D-M"). Narrate every step, usually with `''` as the caption. While
   it speaks nothing is cut; a still screen after a line is cut to a beat; the pointer glides to each click. The voice is Kokoro's once `vmt voice setup` installed it (once, ~350 MB, needs `brew install uv`; `vmt voice
   try '<text>'` plays one; `VM_VOICE` in `~/.vm-toolkit/config.sh` picks it), else macOS's `say`, much more robotic.
   Set the scenario up before `start` (`run`, `apply`, `app
   launch`); while it records, only the app's input, `wait`, `shot` and `caption`, one at a time, and wait with `app
   wait <s>` then one `shot` (not repeated shots: each is an image to read), never `run 'Start-Sleep'`: a `run` is several seconds of still screen (~15 more when it names `R:`). A still screen over 3 s
   is cut (`VM_RECORD_STILL_S`, 0 keeps it), never what changes the screen; to show a hang, where nothing happening is
   the point, `caption '<text>' --keep` keeps every second of it while that caption shows (say how long it waits). A
   recording ends at its limit or with the VM; `stop` then
   still reports it. Needs ffmpeg (`brew install ffmpeg`) and a VM started by 0.3.0 or later (else down and up).
6. Test data or a resource the app reads at startup: `vmt apply <vm dir> <folder> [<guest folder>]` before launching
   (copies it, runs its `check.ps1`, then `apply.ps1`, with `$Dir` set). A server or an account to test against: a
   **fixture** (below).
7. `bash $V/vmt down <vm dir>` when done. The folder stays; `vmt up` boots a fresh clone from it.

A screenshot is evidence of what the app does; a build log is evidence of what compiles. Say which you have.

## checkpoints

A VM's disk goes when it powers off, and with it what was done in the guest: a person's sign-in to an SSO tool,
installed tools, test data. A **checkpoint** keeps that state for the VMs that come after (a ticket's QA after its dev):

1. In the VM, set up what the work needs; for a sign-in, `vmt show` it and ask the person.
2. `bash $V/vmt checkpoint <vm dir> <name> [--note '<what was set up>'] [--resume]`: the guest shuts down cleanly
   (apps write their settings), then its disk becomes the read-only image `<VM root>/<os>/checkpoints/<name>.qcow2`
   (~1 min, ~1 GB; macOS and Linux: the VM's clone kept as `<name>.tart`, instant, sharing what didn't change with the image).
   On macOS the shutdown is the Apple menu's, so apps quit as they would for a person, and one that asks first (RDM:
   "Do you want to quit?") holds it up: the checkpoint is refused, the VM stays up, and the refusal names a screenshot
   of what asks. Answer it (`app click`) and run the checkpoint again; `--force` powers off without letting apps quit
   (the app then reports a crash on its next start). The VM starts from it from then on; `--resume` boots it again right away. Name it after the
   branch or ticket (`devex-610`; `devex-610-2` for a later one, which is built on the first). The note is for the
   VMs that start from it: never secrets.
3. Other VMs: `vmt init <vm dir> <worktree> --product <p> --checkpoint <name>`, then use them as usual. Each is its
   own throwaway copy: what one does never reaches another, or the checkpoint.

What the checkpoint holds is the guest's disk, not the worktree: an app that keeps its settings next to its exe (RDM's
Debug build, in `bin/` on `R:`) keeps them on the Mac, and a VM sharing another worktree doesn't see them.
Nothing deletes a checkpoint but a person: `vmt checkpoint list` (size, age, branch, users; `vmt list` counts them),
`vmt checkpoint show <name>` (and its note), `vmt checkpoint rm <name>...`, refused while a running VM or another
checkpoint is built on it. Agents never delete one: say which can go and let the person run `rm`, or point them at
`vmt dashboard`, which shows what each checkpoint and VM folder is used by and deletes them through `vmt` (a person
clicks). VM folders go with `vmt rm <vm dir>...` (refused while the VM runs). The golden image can't be compacted while
checkpoints exist.

## fixtures

A test that needs something outside the VM (a DVLS instance, a data source, an account) uses a **fixture**: one this
machine keeps in `~/.vm-toolkit/fixtures/<name>/` (`VM_FIXTURES`), never in a repo, so its credentials never reach one.
They work like skills: each `fixture.md` starts with frontmatter (`name`, `description`, `url`, `products`, `access`),
and the list shows only the descriptions; read the whole of the one that applies.

- Whenever a test needs a server, a data source or an account, before asking the person:
  `bash $V/vmt fixture list [--product <p>]` (MCP: `vm_fixtures`; its server's instructions list them too). Decide from
  each description whether it applies, then `vmt fixture show <name>` for how to use it.
- `access: read-only` means use it, never change, add or delete anything in it; `scratch` may be changed.
- Credentials are in the person's login Keychain, named in the frontmatter (`secrets: USERNAME PASSWORD`); the list
  says which are set. Type one with `vmt guest <vm dir> app type --secret <name>.<KEY>` (MCP: `vm_type`'s `secret`)
  into the field you clicked: `vmt` reads it and types it, and you only see `typed <name>.<KEY>`. Never read one
  yourself (`security find-generic-password`, a `secrets.env`), never print it, and never ask for a value in the
  conversation. One not set: ask the person to run `vmt fixture secret <name> <KEY>` (you may run it for them: a
  dialog asks them for the value, and you see only `saved`).
- A new one (the person says "save this server for testing"): `bash $V/vmt fixture new <name>`, fill `fixture.md` with
  them (check the URL answers from this Mac). The `description` is all another agent sees: say what it is and when it
  applies, as a skill's description does. Then `vmt fixture secret <name> <KEY>` for each credential.
- Is it reachable from the guest? Rename its `check.ps1.example` to `check.ps1` (the URL in it), then
  `vmt apply <vm dir> --fixture <name>`: the folder goes to `C:\factory\fixtures\<name>` and its
  `check.ps1`, then `apply.ps1`, run there. An internal server needs the Mac on the office network or VPN.

## Other agents: the MCP server

The plugin declares an MCP server, `vm` (`mcp/server.py`, Python standard library only), with the same jobs as tools:
`vm_products`, `vm_up` (`from_checkpoint`), `vm_build`, `vm_test`, `vm_run`, `vm_app_launch`, `vm_app_stop`,
`vm_wait`, `vm_screenshot` (returns the image and its path; `highlight` regions to point at), `vm_click`, `vm_type`, `vm_key`, `vm_scroll`, `vm_drag`, `vm_record_start`,
`vm_caption` (and its `highlight` and `say`), `vm_record_stop` (a demo video's path), `vm_apply`, `vm_show`,
`vm_checkpoint`, `vm_checkpoints` (list, or one's note), `vm_fixtures` (list, or one's use), `vm_list`, `vm_down`; none deletes a checkpoint. A named VM's
folder is `<VM root>/mcp/<name>`. Claude Code gets it with the plugin; another harness (Codex, Cursor, a FleetView agent
on another provider) adds `python3 -I <plugin dir>/mcp/server.py` as a stdio MCP server. It runs on the machine with
the images: a client elsewhere gets screenshots, but `vm_show` opens the screen (TigerVNC, else Screen Sharing) on that
machine only. A build can take many minutes: give the client a long tool timeout.

## setup

The one-time golden image: walk the user through [references/vm-setup.md](references/vm-setup.md). It needs their
Windows 11 ARM64 ISO, their Artifactory `NuGet.Config` and one keypress, and takes about an hour. One image per guest OS
(`<VM root>/<os>/base.qcow2`), never one per scenario.

## layer <product>

Software a product needs in the guest beyond the golden image (a database, IIS, a server) is a **layer**: a qcow2
overlay on the base, built from the product's `layer/setup.ps1` and `layer/layer.conf` (contract: products.md, Layers).
`bash $V/vmt layer <product> --test` rehearses on a throwaway clone left up to inspect; `--build` creates and freezes
the image (ask first: it writes a VM image). The `console` product's `layer.md` is a worked example and a list of traps.

## new product

A product with no definition: `bash $V/vmt new-product <name>` from the repo creates `.vm/<name>/` (or adds to the
definitions the repo already uses). While the repo shouldn't carry it, put it in this skill's bundled project for the
repo instead (copy `templates/product/` there, commit it to the marketplace repo). Fill every `TODO` with the user,
reading the repo first: `product.sh` (app name, `CODE_PATHS`, targets), per target `target.sh` (guest OS, image, share
check) and the three scripts (`build.ps1` builds what ships, `test.ps1` one test project with a filter, `launch.ps1`
starts the build in the desktop session and prints `LAUNCH OK`). When the product cross-compiles, give its target a
`host-build.sh` too, so it builds on the Mac ([references/products.md](references/products.md), "Building on the Mac").
`bash $V/vmt check <name>` until OK, then prove the scripts on a VM (**use a VM**). The `rdm` and `console` definitions in `projects/devolutions-rdm/` are worked examples.

## Where things are

| What | Where |
|---|---|
| Golden image, layers, guest SSH key, installers | `<VM root>/<os>/` (`vmt root`; default `~/VMs/factory`); macOS and Linux: tart's home `<VM root>/<os>/tart` |
| A VM's clone disk, logs, screenshots, videos, settings (`guest.conf`) | its VM folder (`<VM root>/mcp/<name>/` for the MCP server's) |
| Machine settings: VM root, CPUs, RAM, slots, idle minutes, `VM_HOST_BUILD` | `~/.vm-toolkit/config.sh` (`~/.factory/config.sh` is read first, for older setups) |
| Product definitions | the repo's `.vm/`, else `projects/<project>/` in this skill |
| A TLS-inspecting network's root CAs (Cloudflare WARP's), for the bases | `<VM root>/trust/` (Linux reads it; macOS asks on screen: references/vm-setup-macos.md) |
| Fixtures: servers and accounts to test against, and their credentials | `~/.vm-toolkit/fixtures/<name>/` (never in a repo) |
| What is still missing | `GAPS.md` at the plugin's root |

Credits: the `rdm-windows-vm-test` setup (QEMU Windows 11 ARM64, QMP driving, SMB share), changed to clone one VM per
use from a read-only golden image; extracted from the factory skill, which runs its loop on it.
