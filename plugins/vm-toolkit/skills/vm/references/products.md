# Product definitions: the contract between a repo and its VMs

The toolkit knows nothing about a product. A **product definition** says what the product is, where its code is, and
how a VM of each OS it ships on builds, tests and launches it. Each guest OS is a **target** of the product: RDM on
Windows, macOS and Linux is one product with three targets. Every build and test runs in a VM of the target OS, through
the target's scripts; the host only edits and drives the VMs.

A repo's definitions live in its own `.vm/` folder. Until a repo carries them, the toolkit bundles them in
`projects/<project>/`, picked by `REPO_MATCH` in its `project.sh` against the repo's `origin` remote. The repo's `.vm/`
wins when both exist; moving a bundled project into its repo is copying its product folders to `<repo>/.vm/`.
`vmt products` says which definitions a repo uses; `vmt check [<product>]` checks them and this machine's images.
A folder there without a `product.sh` is not a product, and the toolkit ignores it: `projects/devolutions-rdm/` keeps
the DPM launchers that way (`dpm-desktop/`, `dpm-extension/`), scripts that run the VM, its tunnels and the app from the
Mac rather than through `vmt guest`.

Start one with `vmt new-product <name>` (copies `templates/product/` into the repo's definitions), fill every `TODO`,
then `vmt check <name>` until it says OK. Prove the scripts on a VM: `vmt init <dir> <worktree> --product <name>`, then
`vmt guest <dir> build`, `vmt guest <dir> test <project>`, `vmt guest <dir> app launch` and `app shot`.

## Layout

```
<definitions>/                     <repo>/.vm/, or the toolkit's projects/<project>/ (with a project.sh: REPO_MATCH)
  <product>/
    product.sh                     the product
    targets/<os>/target.sh         one guest target: image and scripts
    targets/<os>/build.ps1         builds what ships, in the guest
    targets/<os>/host-build.sh     optional: builds the same on the Mac (cross-compiled), when the machine allows it
    targets/<os>/test.ps1          runs one test project, in the guest
    targets/<os>/launch.ps1        starts the build in the guest's desktop session
    layer/layer.conf, setup.ps1    optional: the VM layer the targets start from
    layer.md                       optional: notes on how the layer was worked out
~/.vm-toolkit/config.sh            per machine, never committed: VM_ROOT, VM_CPUS, VM_MEM, VM_MAX, VM_SLOT_WAIT_MIN, VM_IDLE_MIN,
                                   VM_HOST_BUILD
```

All are bash 3.2 (the macOS default): no associative arrays. A caller with settings of its own (the factory's profiles)
names a product and adds its settings on top; nothing here is about who calls.

## product.sh

| Variable | Required | Meaning | Example (console) |
|---|---|---|---|
| `APP_NAME` | yes | what agents are told they work on | `Devolutions Console` |
| `CODE_PATHS` | yes | where the product's code is: repo paths, space-separated; `vmt which <path>` picks the product with the longest match | `Console/` |
| `TARGETS` | yes | targets under `targets/`, space-separated; the first is the default | `windows` |

No build or test command lives here: that is the targets' job, in the guest.

## Targets

`target.sh` (read with `TARGET_DIR` set):

| Variable | Required | Meaning |
|---|---|---|
| `GUEST_OS` | yes | the guest OS folder under the VM root (`windows`) |
| `GUEST_DESC` | yes | the guest as agents are told about it (`Windows 11 ARM64 with IIS, …`) |
| `GOLDEN_IMAGE` | no | the image clones start from: `base.qcow2` (default) or a layer this product builds (`<LAYER>.qcow2`); on a tart guest (macOS, Linux), a tart VM: `base` |
| `SHARE_CHECK` | yes | a repo-relative file the shared worktree must contain (proves the right repo is shared) |
| `GUEST_LAUNCH` | yes | starts the app, usually `$TARGET_DIR/launch.ps1` (`launch.sh` on macOS and Linux) |
| `GUEST_BUILD` | unless `HOST_BUILD` | builds in the guest, usually `$TARGET_DIR/build.ps1`. A target with only `HOST_BUILD` builds on the Mac or not at all (macOS: the guest has no SDK; RDM's and the Console's Linux targets: built on the Mac only), and says why when the Mac can't |
| `GUEST_TEST` | no | runs one test project in the guest, usually `$TARGET_DIR/test.ps1` (`test.sh` on Linux); without it, `guest test` is a harness error (macOS: Mac code is tested on the Mac itself) |
| `HOST_BUILD` | no | a bash script that builds what `build.ps1` builds, on the Mac (cross-compiled for the guest), usually `$TARGET_DIR/host-build.sh` |

The scripts run in the guest with the worktree at `R:` (Windows), sent by `vmssh`, which runs in SSH's session 0 (no
desktop); `scripts/vm/win-desktop.ps1`, sent ahead of a script, defines `Invoke-InDesktop`, which runs a script in the
signed-in desktop session (an Interactive scheduled task) and returns its output and exit code. A macOS guest's scripts
are bash, run as `admin` over SSH, with the worktree at `"$R"` (`/Volumes/My Shared Files/wt`); `open` from there
starts an app in the signed-in desktop session. A Linux guest's are bash too, as `admin`, with the worktree at `"$R"`
(`/mnt/wt`); `vmt-desktop <command>` (the image's) starts an app in the desktop session. The inputs of a bash script are shell variables set before it: `$Project`, `$Filter`, and `$NoBuild` (`1`, or empty). Callers run them through `scripts/guest.sh` (`vmt guest`, the MCP server's `vm_build`, `vm_test`,
`vm_app_launch`), which sets their inputs and reads their verdict:

| Script | Inputs | Must | Ends with |
|---|---|---|---|
| `build` | `$Project` (empty: build what ships) | stop the running app first (it locks its files on the share) | `BUILD EXIT CODE: <n>` |
| `test` | `$Project`, `$Filter` (may be empty), `$NoBuild` | run that test project only; with `$NoBuild`, on what the last whole build left (`dotnet test --no-build`) | `TEST EXIT CODE: <n>` |
| `launch` | none | stop any running instance; start the built app in the signed-in desktop session (run again to restart it). A server or web app: deploy or start it, wait until it answers, then open the browser at its URL in the desktop session | `LAUNCH OK` once it is starting (a server: once its page answers) |

### Building on the Mac (`HOST_BUILD`)

A target whose toolchain cross-compiles (.NET with `EnableWindowsTargeting`) can build on the Mac, into the shared
worktree, so its VMs only test and run: a build boots no VM, VMs need less CPU and RAM, and a role that only builds needs
none. It is used unless the machine's `~/.vm-toolkit/config.sh` says `VM_HOST_BUILD=no`; then the target builds in the
guest as before. Then:
- `guest build` runs `HOST_BUILD` on the Mac, with `$WORKTREE` and `$PROJECT` (empty: what ships) set; it must print
  `BUILD EXIT CODE: <n>`, and stop without it when the harness is at fault (no SDK). Same time box, same verdicts.
- `guest test <project>` builds that project on the Mac first, then runs the test script in the guest with `$NoBuild`
  always set: the guest never builds a host-built worktree (its restore would rewrite `obj/` with its own paths).
- A worktree built one way and then the other: `guest build --clean` once.
- `HOST_BUILD --check` (with `$WORKTREE`): exit 0 when this Mac can build that worktree, else print why and exit non-zero;
  guest.sh then builds in the guest and says why (`info` and `build` print it). That fallback is the last resort (30
  minutes and more over the share, against about 5 on the Mac): fix the reason on the Mac when it can be fixed, else
  the user decides. RDM checks for its cross-compile fix in the worktree's commit and a .NET 10 SDK.

The output must be what the guest's build makes, not just compile. Before adding `HOST_BUILD`, prove on a VM that the
Mac-built app launches and does its main jobs (in RDM: open an RDP and an SSH session, which need native files), and
that each test project runs with `--no-build`. Traps found on RDM and the Console (2026-11-17): a plain `net10.0` test
project gets a macOS app host, which xUnit v3 can't start in the guest (`-p:DefaultAppHostRuntimeIdentifier=win-<arch>`);
projects without `EnableWindowsTargeting` fail with NETSDK1073 (`-p:EnableWindowsTargeting=true`); NuGet packages whose
`.targets` pick native files by the build host's OS (`IsOSPlatform('Windows')`) copy the Mac's or none (GAPS V91, fixed in
RDM's `.props`); RDM's Debug trim keeps only the build machine's `runtimes/` natives in a portable project
(`-p:RdmTrimDebugOutput=false`).

Exit code rules: a non-zero code with restore or SDK errors (`NU…`, `NETSDK…`, `MSB4236`) is a harness error; any other
non-zero code is the change's fault. When the harness is at fault (no `R:`, no SDK), stop **without** printing the
`EXIT CODE` line: `guest.sh` then exits 3 (harness error), which a caller must never blame on the change.

## Layers

One golden image per guest OS (`<VM root>/<os>/base.qcow2`, [vm-setup.md](vm-setup.md)), shared by every product.
Disk is the limit: never an image per scenario or per ticket. Software a product needs on the machine (servers,
databases, services) goes in a **layer**: a qcow2 overlay on `base.qcow2` that stores only its own changes (the
Console's IIS, SQL Server Express, PostgreSQL and four DVLS instances: 6 GB). State one test needs belongs in a setup
folder applied inside the throwaway clone (`vmt apply`, `scripts/apply.sh`), where it costs time, not disk.

`layer/layer.conf` (bash, read with `VM_HOME` set, and `FACTORY_VM_HOME` for older ones):

| Variable | Required | Meaning |
|---|---|---|
| `LAYER` | yes | the image name: `<LAYER>.qcow2`, which a target names in `GOLDEN_IMAGE` |
| `LAYER_FILES` | no | host files copied to the guest's `C:\factory\layer\` (installers without a public URL live in `<VM home>/installers/`, never in the repo) |
| `LAYER_DIRS` | no | `<guest folder>=<host folder>` pairs, copied to `C:\factory\layer\<guest folder>\` |

It may print why it can't build on this machine and `return 1` (a missing installer).

`layer/setup.ps1` runs in the guest, elevated, in the desktop session (installers such as PostgreSQL's fail from SSH).
Every step checks whether it is already done and skips it, so a failed run is started again rather than from scratch
(the template's `Step` helper). It logs to `C:\factory\layer\setup.log` and ends it with `LAYER SETUP OK` or
`LAYER SETUP FAILED: <why>`. Generated credentials go to `C:\factory\secrets\` (administrators only), never to the log.

`vmt layer <product> --test` rehearses it on a throwaway clone of `base.qcow2`, left up to inspect; `--build` creates
the layer, fills it, removes the setup's files, trims, shuts down and freezes it.

## What stays out of a definition

Credentials (NuGet feeds, VM keys, generated passwords), installers, VM images and anything specific to one machine.
They live under the VM home or `~/.vm-toolkit/`, never in a repo.
