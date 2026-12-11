# DPM desktop in a macOS, Linux or Windows VM

`dpm-desktop-vm` runs a DPM desktop build in a throwaway macOS, Linux (Ubuntu) or Windows 11 VM on your Mac, and drives it
from the Mac through its accessibility tree: the same automation ids the tests use
(`DPM/docs/testing/AUTOMATION_IDS.md` in the RDM repo), read and pressed through the macOS accessibility API, Linux's
AT-SPI or Windows' UI Automation rather than by mouse coordinates. Use it to:

- try a change on a clean macOS, Linux or Windows: no installed DPM, no data, no keychain items from your own use;
- let an agent drive DPM without touching your desktop, your mouse or your DPM;
- reproduce a bug on a fresh machine and hand someone the exact commands.

## Who can run it

**An Apple silicon Mac only.** The VMs run on Apple's Virtualization framework (through [tart](https://tart.run)),
which exists only on Apple hardware, and Apple's licence allows two macOS VMs at a time per Mac. The Linux VMs use the
same tools and need no extra licence; the Windows VMs run on QEMU, with the toolkit's Windows 11 ARM64 image.

On a Windows PC there is nothing to run: read [How it works](#how-it-works) to know what a Mac teammate or an agent can
do with it. DPM on a Windows PC is driven the same way (by automation id) by UI Automation directly on the machine,
with `DPM/tools/qa/dpm-qa.ps1`.

## Requirements: vm-toolkit

`dpm-desktop-vm` ships in the **vm-toolkit**, a Claude Code plugin that clones, boots, shares a worktree into and stops
the VMs (its `vmt` command); it lives beside the toolkit's definitions for the RDM repo
(`skills/vm/projects/devolutions-rdm/dpm-desktop/`). The plugin is published in Xavier Fortin's marketplace
(`xfortin-devolutions/skills-marketplace` on GitHub, so your GitHub account needs access to it):

```bash
claude plugin marketplace add xfortin-devolutions/skills-marketplace
claude plugin install vm-toolkit@xfortin-skills-marketplace
```

(or, inside Claude Code, `/plugin marketplace add xfortin-devolutions/skills-marketplace` then
`/plugin install vm-toolkit@xfortin-skills-marketplace`). `claude plugin update vm-toolkit@xfortin-skills-marketplace`
takes a newer version. The script finds the toolkit's other scripts beside it. An alias for the newest installed
version (in your shell profile):

```bash
alias dpm-desktop-vm='bash "$(ls -d ~/.claude/plugins/cache/*/vm-toolkit/*/skills/vm | sort -V | tail -1)/projects/devolutions-rdm/dpm-desktop/dpm-desktop-vm"'
```

With a clone of the marketplace instead: `alias dpm-desktop-vm='bash <clone>/plugins/vm-toolkit/skills/vm/projects/devolutions-rdm/dpm-desktop/dpm-desktop-vm'`.

## Requirements: an RDM checkout

Run `dpm-desktop-vm` from inside a checkout or worktree of the RDM repo, or point `DPM_WT` at one: it stops without
one. The plugin brings only the launcher; the RDM repo brings what it runs and what drives it:

- **the build.** `deploy` publishes that worktree's `DPM/src/DPM.Desktop` on the Mac and copies it into the VM, so the
  VM runs the change you are testing.
- **the utils scripts.** `DPM/tools/qa` holds what drives DPM from the Mac: the QA probe that reads and presses its
  automation ids (`macos-probe`, built once into `~/Applications`, and `linux-probe`; on Windows the QA machines' own
  `TestAutoE2E/tools/desktop-probe.ps1`), `browser-login.ps1` that completes the sign-in page DPM hands to a browser,
  and `dpm-qa.ps1` for the test accounts.

## One-time setup (Mac)

1. **Tools**: the vm-toolkit (above), Node.js (`brew install node`), the .NET 10 SDK DPM builds with, and Homebrew's
   `tart` (step 2 installs it).
2. **The base image**: follow the vm-toolkit's macOS setup,
   [references/vm-setup-macos.md](../../../references/vm-setup-macos.md). It downloads
   macOS (~25 GB) once and makes the `base` image every VM is cloned from. To run two VMs at once, set `VM_MAX=2` in
   `~/.vm-toolkit/config.sh`.
3. **Cloudflare WARP** (skip when your Mac doesn't run it): WARP inspects HTTPS, so `base` must trust its root, or
   every HTTPS call from DPM fails: [vm-setup-macos.md, section 5](../../../references/vm-setup-macos.md#5-behind-cloudflare-warp-a-tls-inspecting-network).
   WARP also drops some of the VM's traffic (github.com, devolutions.net time out). `dpm-desktop-vm` fixes that one on
   its own: see [the proxy](#how-it-works).
4. **A signing certificate** (recommended): with an Apple Development certificate in your keychain, the probe is
   signed with it, and its macOS grants follow that signature: a rebuild of the probe keeps them. Without one it is
   signed ad hoc, and every rebuild needs the grants again.
5. **Optional: grant the probe in `base`, once.** The probe needs Accessibility and Screen Recording, which macOS only
   gives on screen. Without this step, `dpm-desktop-vm up` installs the probe in each new VM and `dpm-desktop-vm grant`
   asks for the grants there (a person clicks them on in `dpm-desktop-vm screen`, every VM). With it, they are given in
   `base` itself, so every VM cloned from it starts with them; it adds the probe app and its grants to every VM cloned
   from your `base`, whatever the product, and is redone after a macOS update of `base` (an APFS clone is independent
   once made, so a checkpoint or layer would need the same). With
   `H=~/VMs/factory/macos`, `S="ssh -i $H/id_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"` and
   a `probe` that runs the probe in the VM:
   ```bash
   probe() { $S admin@$IP 'r=$(mktemp -u /tmp/r-XXXX); open -W -n -g "$HOME/Applications/DPM QA Probe.app" --args --reply $r --cwd $HOME --session base '"$*"'; cat $r; rm -f $r $r.code'; }
   bash DPM/tools/qa/macos-probe/build.sh            # on the Mac, from an RDM worktree, if ~/Applications/DPM QA Probe.app is missing
   TART_HOME=$H/tart tart run base &                 # base, in a window
   IP=$(TART_HOME=$H/tart tart ip base)
   tar -C ~/Applications -cf - "DPM QA Probe.app" | $S admin@$IP 'mkdir -p ~/Applications && tar -C ~/Applications -xf -'
   probe request                                     # then turn DPM QA Probe on in both settings (below)
   probe check                                       # both granted
   ```
   - In the VM: **System Settings > Privacy & Security > Accessibility** and **Screen & System Audio Recording**, turn
     DPM QA Probe on in both (password `admin`, the VM image's own account; "Later" if it offers to quit the app).
   - The screenshot prompt: `$S admin@$IP 'open -a Finder ~'`, `probe attach $($S admin@$IP pgrep -x Finder)`,
     `probe screenshot`, then Allow "DPM QA Probe is requesting to bypass the system private window picker" in the VM.
     Then `probe stop` and `$S admin@$IP 'rm -rf ~/Library/Caches/dpm-qa-probe'`.
   - Shut down cleanly: `$S admin@$IP 'osascript -e "tell application \"loginwindow\" to «event aevtshut»"'`. Never
     `osascript` to another app over SSH: it raises an Automation prompt.

   `rsync` into that path fails against the guest's rsync (the spaces), hence `tar`. Redo this after a macOS update in
   `base`, or when the probe is signed with another certificate. The picker approval comes back about monthly: when
   the prompt shows in VMs, redo the screenshot step in `base`. `dpm-desktop-vm up` still copies a newer probe into each VM,
   and `dpm-desktop-vm grant` gives the grants to one VM only.
6. **Linux** (only to run `dpm-desktop-vm --linux`): the vm-toolkit's Linux base
   ([references/vm-setup-linux.md](../../../references/vm-setup-linux.md)), with the WARP root trusted in it; optionally the probe and the accessibility switch in that `base`
   ([Linux](#linux)).

## Everyday use

From inside any RDM worktree, with the alias [above](#requirements-vm-toolkit) (each worktree gets its own VM,
`<vm root>/mcp/dpm-<worktree folder>`):

```bash
dpm-desktop-vm up                     # VM, proxy, probe (seconds when it is already up)
dpm-desktop-vm deploy                 # builds this worktree's DPM on the Mac and copies it into the VM
dpm-desktop-vm start                  # starts it on a fresh data root, with --automation
dpm-desktop-vm tree --ids-only        # every element that has an automation id
dpm-desktop-vm invoke --id Dpm.Workspace.Start.Cloud
dpm-desktop-vm set --id Dpm.Workspace.Start.Address --value name@company.com
dpm-desktop-vm find --id Dpm.Vaults.Root --timeout 90     # waits for it: doubles as "wait for this screen"
dpm-desktop-vm screenshot             # DPM's window, as a PNG on the Mac
dpm-desktop-vm log 200                # DPM's log in the VM
dpm-desktop-vm stop                   # quits DPM and deletes its data root
dpm-desktop-vm down                   # stops the VM; its disk is deleted
```

`dpm-desktop-vm help` lists every command. The probe verbs (`tree`, `find`, `invoke`, `set`, `show`, `focus`, `click`, `type`,
`key`, `menu`, `idle`, `windows`) behave as in the local probe; `--in`, `--name` and `--type` narrow a search.
`invoke`, `set` and `show` go through the accessibility API; `click`, `type` and `key` are real input in the VM, which
is safe there: it is not your desktop.

- **Watch it**: `dpm-desktop-vm screen` opens the VM's screen (TigerVNC, else Screen Sharing). Closing that window leaves the
  VM running.
- **Another build**: `dpm-desktop-vm deploy` again; it stops the DPM it replaces.
- **The menu bar and the status item**: `dpm-desktop-vm menu --value "Tools>Password generator"`,
  `dpm-desktop-vm menu --extras --value "Open"`. A wrong item lists what that menu offers, so `"Tools>?"` shows its items.

## Signing in

Credentials never go on a command line. Where one is needed, an `<account>` names it, and `dpm-desktop-vm` reads it on the Mac
and hands it to the VM in a one-use file:

- `--secret <account>` instead of `--value` (on `set` or `type`) types its password, `--secret-user <account>` its
  username. Outputs show `[secret hidden]`.
- `<account>` is looked up in order: a FleetView test account; a keychain entry made by
  `pwsh DPM/tools/qa/dpm-qa.ps1 secret-set`; then `~/automation/creds.json`, the credentials file of the browser
  extension's automation (`DPMBrowserExtension/automation/creds.example.json` shows its shape; `DPM_VM_CREDS` points at
  another). In that file an account is a server's address or nickname, which picks its top user, and
  `#1`, `#2`… or `#<username>` picks one of its `users`: `"https://dvls.example.loc/dvls8#1"`.

**Cloud.** The sign-in page is a web page inside DPM, which macOS's accessibility tree does not reach: type into it
blind.

```bash
dpm-desktop-vm invoke --id Dpm.Workspace.Start.Cloud
dpm-desktop-vm set --id Dpm.Workspace.Start.Address --secret-user <account>
dpm-desktop-vm invoke --id Dpm.Workspace.Start.Continue
sleep 10                                  # the page loads
dpm-desktop-vm type --secret <account>; dpm-desktop-vm key --value return
dpm-desktop-vm find --id Dpm.Vaults.Root --timeout 90
```

For a staging account, first press the version in the status bar ten times
(`for i in $(seq 10); do dpm-desktop-vm invoke --id Dpm.Shell.Version; done`) and accept the offer to use staging.

**Devolutions Server.** DPM sends the sign-in to "the browser": under `--automation` it writes the link to a file
instead. `dpm-desktop-vm browser-login <account>` picks that link up and signs in on the Mac, in a throwaway headless Chrome
(needs PowerShell 7, `brew install powershell`, and Chrome or Edge); DPM then finishes on its own. Add `--headed` to
watch it, `--out shot.png` to keep the last page.

```bash
dpm-desktop-vm invoke --id Dpm.Workspace.Start.Server
dpm-desktop-vm set --id Dpm.Workspace.Start.Address --value https://dvls.example.loc/dvls8
dpm-desktop-vm invoke --id Dpm.Workspace.Start.Continue
dpm-desktop-vm browser-login "https://dvls.example.loc/dvls8#1"
dpm-desktop-vm find --id Dpm.Vaults.Root --timeout 90
```

Don't sign a shared test user out of DPM: signing out ends every session of that user, other people's included.
`dpm-desktop-vm stop` (or `down`) deletes DPM's data without signing out.

## Linux

`dpm-desktop-vm --linux <command>` (or `DPM_VM_TARGET=linux`) does the same in an Ubuntu VM: every command above works,
with the same automation ids and the same output. Its VM folder is `<vm root>/mcp/dpm-linux-<worktree folder>`, so a
macOS and a Linux VM of one worktree run side by side.

- **One-time setup**: the vm-toolkit's Linux base ([references/vm-setup-linux.md](../../../references/vm-setup-linux.md)), with the WARP root
  trusted in it. Optionally, as on macOS, the probe and its grant go in `base` itself, so every VM cloned from it
  starts with them; without it, `dpm-desktop-vm --linux up` installs the probe and turns the switch on in each VM, with
  no person needed. Linux's one grant is the session's accessibility switch, which needs no click:
  ```bash
  H=~/VMs/factory/linux
  S="ssh -i $H/id_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
  TART_HOME=$H/tart tart run --no-graphics base &   # no window needed
  IP=$(TART_HOME=$H/tart tart ip base)               # wait until SSH answers and GNOME has signed admin in
  $S admin@$IP 'mkdir -p ~/.local/share/dpm-qa-probe'
  scp -i $H/id_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    DPM/tools/qa/linux-probe/probe.py admin@$IP:.local/share/dpm-qa-probe/probe.py
  $S admin@$IP 'export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
    gsettings set org.gnome.desktop.interface toolkit-accessibility true
    python3 -W ignore ~/.local/share/dpm-qa-probe/probe.py check'   # accessibility: granted
  $S admin@$IP 'sudo -n shutdown -h now'
  ```
  The switch is kept in the user's dconf database (`~/.config/dconf/user`), so it survives the clone. `dpm-desktop-vm --linux
  up` still copies a newer probe into each VM, and turns the switch on in a VM whose base lacks it.
- **The probe** is `DPM/tools/qa/linux-probe/probe.py`, Python over AT-SPI (Avalonia 12 publishes its tree there once
  the session's accessibility is on). Ubuntu's desktop already has `python3-gi` and `libXtst`.
- **Real input and screenshots** go through X: DPM runs under XWayland in the GNOME (Wayland) session, so the probe
  clicks and types with XTest and reads DPM's window with `XGetImage`. `cmd` in a chord means `ctrl`.
- **The proxy**: .NET on Linux ignores the desktop's proxy setting, so the probe starts DPM with `http_proxy` and
  `https_proxy` pointing at the tunnel instead.
- **No `secret-tool`** in the base: DPM keeps its store key in its file fallback, which is fine for a throwaway VM.
- `menu --extras` (the status item) has no Linux equivalent.

```bash
dpm-desktop-vm --linux up && dpm-desktop-vm --linux deploy && dpm-desktop-vm --linux start
dpm-desktop-vm --linux invoke --id Dpm.Workspace.Start.Server
dpm-desktop-vm --linux set --id Dpm.Workspace.Start.Address --value https://dvls.example.loc/dvls8
dpm-desktop-vm --linux invoke --id Dpm.Workspace.Start.Continue
dpm-desktop-vm --linux browser-login "https://dvls.example.loc/dvls8"
dpm-desktop-vm --linux find --id Dpm.Vaults.Root --timeout 90
```

## Windows

`dpm-desktop-vm --windows <command>` (or `DPM_VM_TARGET=windows`) does the same in a Windows 11 ARM64 VM, with the same
automation ids. Its VM folder is `<vm root>/mcp/dpm-windows-<worktree folder>`.

- **One-time setup**: the vm-toolkit's Windows image ([references/vm-setup.md](../../../references/vm-setup.md)), with
  the WARP root in the machine's trusted roots. Nothing to grant: UI Automation needs no permission, so there is no
  base step and `grant` does nothing.
- **The probe** is `TestAutoE2E/tools/desktop-probe.ps1`, the driver `dpm-qa.ps1` uses on a Windows QA machine
  (Windows PowerShell 5.1, built into the guest). `up` copies it into the VM (`~\dpm-qa-probe`) when it changed.
- **The desktop session**: SSH lands in Windows' session 0, where UI Automation sees no window. Each probe call runs in
  `rdmtest`'s signed-in session instead, through the toolkit's `scripts/vm/win-desktop.ps1` (an Interactive scheduled
  task, with no console window to steal the focus): about 4 s a call.
- **`deploy`** stops a running DPM first, since Windows locks the files of a running program; the copy is a tar over
  `scp` into `~\dpm`, since the guest has no rsync.
- **No proxy**: QEMU's network leaves from the Mac's own sockets, which WARP carries.
- **What differs**: DPM has no menu bar on Windows (`menu --extras --value Open` is the tray icon's menu), and no
  `windows` verb; `headings` and `--index <n>` (the nth match of `find`) are Windows only. `click`, `type` and `key` are
  real input in the VM's session.

```bash
dpm-desktop-vm --windows up && dpm-desktop-vm --windows deploy && dpm-desktop-vm --windows start
dpm-desktop-vm --windows invoke --id Dpm.Workspace.Start.Server
dpm-desktop-vm --windows set --id Dpm.Workspace.Start.Address --value https://dvls.example.loc/dvls8
dpm-desktop-vm --windows invoke --id Dpm.Workspace.Start.Continue
dpm-desktop-vm --windows browser-login "https://dvls.example.loc/dvls8"
dpm-desktop-vm --windows find --id Dpm.Vaults.Root --timeout 90
```

## How it works

| Piece | What it does | Why |
|---|---|---|
| `vmt` (vm-toolkit) | clones `base` into a VM per worktree, `--keep` so it never idles off | instant APFS clones; nothing kept between VMs |
| `base` (optional step) | holds the probe and its grants (macOS: Accessibility and Screen Recording; Linux: the session's accessibility switch); without it, each VM gets them from `up` and `grant` | macOS grants can only be given on screen; in `base` they reach every clone, and a macOS update there is granted again in the same session |
| `deploy` | `dotnet publish -c Debug -r osx-arm64` (or `linux-arm64`, `win-arm64`) `--self-contained -p:PublishAot=false`, then `rsync` into the VM's `~/dpm` (Windows: tar over `scp`) | the macOS VM has no .NET, and an AOT build for Linux can't be made on a Mac; DPM started from the shared folder takes minutes to open (11 s from the VM's disk) |
| the probe (`DPM/tools/qa/macos-probe`, "DPM QA Probe.app"; `DPM/tools/qa/linux-probe/probe.py`; `TestAutoE2E/tools/desktop-probe.ps1`) | reads and acts on DPM's accessibility tree; runs in the VM, started over SSH (`open` on macOS, a scheduled task in the desktop session on Windows) | started through LaunchServices, macOS checks the probe's own Accessibility grant instead of sshd's |
| the toolkit's `scripts/vm/proxy.mjs` + an `ssh -R` tunnel | an HTTP proxy on the Mac, reached from the VM at `127.0.0.1:3128`: the macOS VM's system proxy, the `http_proxy` DPM starts with on Linux | the VM's traffic leaves from the Mac's own connections, which WARP carries; on macOS DPM (.NET) and its sign-in webview follow the system proxy, on Linux .NET reads only the variables |

Logs and screenshots on the Mac: `<VM folder>/dpm-vm/` (`publish.log`, `proxy.log`, `shots/`).

## When something goes wrong

| Symptom | Cause, and what to do |
|---|---|
| `dpm-desktop-vm up` waits for a slot | two macOS VMs already run (`vmt list`), or `VM_MAX` is 1 in `~/.vm-toolkit/config.sh` |
| `vmt init` fails on the share check | the worktree must be this repo's root checkout (it looks for `RemoteDesktopManagerMac.sln`) |
| "You must install .NET" in the VM | a framework-dependent build was started: use `dpm-desktop-vm deploy`, which bundles the runtime |
| DPM takes minutes to open | it was started from `/Volumes/My Shared Files/...`; `dpm-desktop-vm start` runs the deployed copy |
| "Accessibility is not granted to DPM QA Probe" | `base` lacks the grants (never given, a macOS update, or the probe signed with another certificate): one-time setup step 5, then `vmt rm` the VM folder and `dpm-desktop-vm up` again. `dpm-desktop-vm grant` fixes this one VM only |
| Windows: "no desktop session for rdmtest" | autologon stopped at the sign-in screen: `dpm-desktop-vm --windows vmshot` shows where; `down`, then `up` |
| Linux: "Accessibility is off in this session" | `dpm-desktop-vm --linux grant` turns it on in this VM; give it to the Linux `base` too ([Linux](#linux)) |
| VM folders made from the old `dpm-vm-probe` checkpoint don't boot | the checkpoint is gone: `vmt rm` them, `dpm-desktop-vm up` clones `base` |
| keys or text go nowhere | a macOS dialog in the VM has the keyboard: `dpm-desktop-vm vmshot` shows it, answer it in `dpm-desktop-vm screen` |
| `type` right after a chord like `cmd+a` types nothing | known probe behaviour: press a plain key between them (`key --value right`) |
| "sshd-keygen-wrapper wants access to control System Events" | an `osascript` run over `dpm-desktop-vm ssh`: it waits on that prompt for ever. Click Don't Allow; use the probe instead (`windows`, `menu`) |
| HTTPS errors in DPM | WARP's root isn't trusted in `base` (setup step 3) |
| timeouts to devolutions.net or github.com | the proxy tunnel is down (`dpm-desktop-vm status`): `dpm-desktop-vm up` restarts it |
