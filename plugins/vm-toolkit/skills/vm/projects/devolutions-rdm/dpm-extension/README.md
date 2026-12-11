# The DPM browser extension in a macOS, Linux or Windows VM

`dpm-vm` starts a throwaway macOS, Linux (Ubuntu) or Windows 11 VM on your Mac with Remote Desktop Manager and a browser
running the DPM extension (Chrome for Testing and Firefox; on macOS also Safari), and opens tunnels so the extension's
automation scripts (`DPMBrowserExtension/automation` in the RDM repo) and MCP browsers on the Mac drive that browser.
Use it to:

- test the extension against RDM (native messaging, association) on a clean macOS, Linux or Windows;
- run the automation setups (`--vm`) and the real toolbar popup in a browser that isn't yours;
- test Safari and Firefox builds without touching the browsers on your Mac.

**An Apple silicon Mac only** (Apple's Virtualization framework, through [tart](https://tart.run), for macOS and Linux;
QEMU for Windows 11 ARM64). Apple's licence allows two macOS VMs at a time per Mac.

## Requirements: vm-toolkit

`dpm-vm` ships in the **vm-toolkit** plugin (`xfortin-devolutions/skills-marketplace` on GitHub; your account needs
access to it), beside the toolkit's definitions for the RDM repo:

```bash
claude plugin marketplace add xfortin-devolutions/skills-marketplace
claude plugin install vm-toolkit@xfortin-skills-marketplace
# in your shell profile: the newest installed version
alias dpm-vm='bash "$(ls -d ~/.claude/plugins/cache/*/vm-toolkit/*/skills/vm | sort -V | tail -1)/projects/devolutions-rdm/dpm-extension/dpm-vm"'
```

DPM desktop has its own launcher: [../dpm-desktop/README.md](../dpm-desktop/README.md).

## Requirements: an RDM checkout

Run `dpm-vm` from inside a checkout or worktree of the RDM repo, or point `DPM_WT` at one: it stops without one. The
plugin brings only the launcher; the RDM repo brings what it runs and what drives it:

- **the builds.** The VM shares that worktree, and RDM runs from its build for the target. The extension builds in
  `DPMBrowserExtension/dist/` (`chrome-mv3`, `firefox`, `safari`) are copied into the VM at each start.
- **the utils scripts.** `DPMBrowserExtension/automation` runs on the Mac and reaches the VM's browser through the
  launcher's tunnels: the `pnpm automation` setups that sign the extension in to a workspace, the real toolbar popup,
  typing a credential. Its `datasource-utils` scripts create the test data the extension reads. The tunnel ports are
  the ones `automation/lib/vm.ts` expects.

## Everyday use

```bash
dpm-vm up                 # VM, proxy, tunnels, keep-active loop, RDM, Chrome with the extension; prints the CDP address
dpm-vm chrome             # restart Chrome on the same profile, with the current build (after a rebuild)
dpm-vm firefox            # Firefox with dist/firefox, installed as a temporary add-on
dpm-vm safari [<url>]     # macOS: Safari with dist/safari in a signed app (safari/README.md)
dpm-vm status | ssh [cmd] | show | keep-active
dpm-vm down               # stops all of it; the VM's disk is deleted
dpm-vm --linux <command>  # the same in the Linux VM (or DPM_VM_TARGET=linux); no safari there
dpm-vm --windows <command> # the same in the Windows VM (or DPM_VM_TARGET=windows); no safari there
```

| | macOS (default) | Linux (`--linux`) | Windows (`--windows`) |
|---|---|---|---|
| VM folder (`DPM_VM_DIR`) | `<vm root>/mcp/dpm` | `<vm root>/mcp/dpm-linux` | `<vm root>/mcp/dpm-windows` |
| Chrome's CDP on the Mac (`DPM_CDP_PORT`) | `127.0.0.1:19333` | `127.0.0.1:19334` | `127.0.0.1:19335` |
| Mac proxy (`DPM_PROXY_PORT`) | `:18080` | `:18081` | none: QEMU's network already leaves from the Mac |
| Firefox | BiDi `19222`, Marionette `12828` (same numbers in the VM) | the macOS ports: one of the two Firefoxes at a time | BiDi `19223`, Marionette `12829` |
| Safari's WebDriver (macOS only) | `127.0.0.1:14444` | | |

The VMs have their own folders and ports, so all three can run at once, Firefox aside (table). Scripts on the Mac then:
- `chromium.connectOverCDP("http://127.0.0.1:19333")`; the automation setups with `--vm` (`pnpm automation dvls --vm`)
  attach there, and with `DPM_VM_TARGET=linux` or `windows` beside `--vm` to that VM's (`automation/lib/vm.ts` holds
  the ports);
- `DPM_BROWSER=firefox` or `DPM_BROWSER=safari` with `--vm` for the other browsers; `firefox-mcp-dpm.mjs --vm` attaches
  the Firefox MCP to the VM's Firefox (the Windows VM's with `DPM_VM_TARGET=windows`).

Options: `up --no-rdm`, `up --ext <path in the worktree>` (default `DPMBrowserExtension/dist/chrome-mv3`);
`DPM_EXT_DIR=<absolute path>` loads a build from anywhere (another worktree's, a QA release's), `DPM_FIREFOX_EXT_DIR`
and `DPM_SAFARI_DIR` likewise; `DPM_FIREFOX_APP` (macOS), `DPM_FIREFOX_TARBALL` (Linux) or `DPM_FIREFOX_INSTALLER`
(Windows) puts another Firefox in, `DPM_CFT_ZIP` (Windows) another Chrome for Testing;
`DPM_VM_KEEP_ACTIVE=0` at `up` lets the VM go idle (to test the extension's idle sign-out). The VM keeps the worktree it was first started with until `dpm-vm down`;
the extension builds are copied in at each start, so they can come from any worktree.

Before `up`: build RDM for the target in the shared worktree (`vmt init <dir> <worktree> --product rdm --target macos`
or `windows`, then `vmt guest <dir> build`, which builds on the Mac; or any RDM VM folder of that worktree), and the
extension (`pnpm build`, `pnpm safari-vite` for Safari, `TARGET=firefox ./node_modules/.bin/vite build` for Firefox).

## How it works

`up`, in order:
1. `vmt init` (first time: product `rdm`, sharing the worktree) and `vmt up --keep`: a clone of `base`, ~30 s. `--keep`
   so it never idles off, which would cut the tunnels.
2. The toolkit's `scripts/vm/proxy.mjs` on the Mac and one SSH process with two forwards: the VM's `127.0.0.1:3128` to
   the Mac's proxy (`-R`), and the Mac's CDP port to Chrome's `9333` in the VM (`-L`). Pids and logs in
   `<VM folder>/dpm/`. Behind Cloudflare WARP, the VM's own traffic to some sites times out; through the Mac it
   doesn't. An HTTP proxy, not SOCKS: .NET (RDM) ignores SOCKS.
3. A keep-active loop: a Shift tap over VNC every minute. The extension signs a workspace out after its idle timeout,
   read from the OS idle time (`chrome.idle`), which CDP input never resets.
4. macOS: the VM-wide web and secure web proxy (`networksetup`), which Safari, RDM and RDM's webviews follow. Linux has
   none that .NET reads: RDM gets `http_proxy`/`https_proxy` instead.
5. RDM, started from the share, and a wait for its native messaging manifest, which it writes at each start. Chrome for
   Testing reads native messaging hosts from `<profile>/NativeMessagingHosts`, so the manifest is copied there.
6. The build copied to the VM's own disk (`~/ext`: after a rebuild, the VM's view of the share can still list deleted
   files), and Chrome for Testing started headed with CDP on `9333`, profile `~/cft-profile`, the proxy, and the
   extension loaded unpacked (branded Chrome ignores `--load-extension`). Its ID is the store build's
   (`neimonjjffhehnojilepgfejkneaidmo`, from the manifest key), which RDM's manifest already allows.

### Windows

The Windows VM is the toolkit's Windows 11 ARM64 image on QEMU ([vm-setup.md](../../../references/vm-setup.md)), with
the WARP root in the machine's trusted roots. `up` differs from the steps above in these ways:

- **No proxy.** QEMU's user network sends the guest's traffic from the Mac's own sockets, which WARP carries: github.com,
  devolutions.net and the lab DVLS answer directly. One SSH tunnel carries the CDP port (`-L`).
- **The desktop session.** SSH lands in Windows' session 0, which has no desktop. RDM starts through the RDM target's
  `launch.ps1`; Chrome and Firefox through the toolkit's `scripts/vm/win-desktop.ps1`, which runs a script in
  `rdmtest`'s signed-in session as an Interactive scheduled task (`conhost --headless`: no console window steals the
  focus).
- **Chrome for Testing** for win64 (Google publishes none for Windows ARM64; Windows 11 runs it under x64 emulation), at
  the version of Playwright's build on the Mac. Downloaded once into `<vm root>/windows/dpm-cache/`, unpacked as
  `~\cft` in each new VM. It reads native messaging hosts from Chrome's own registry key, where RDM registers its host
  at start: no copy into the profile.
- **Chrome runs with `--no-sandbox`.** Sandboxed under x64 emulation, about one new Chrome process in four crashed
  (`0xc0000008` in `ntdll`), and with it the tab a script had just opened ("Target crashed"); without the sandbox, 48
  setups in a row passed, the first one after `up` included.
- **Firefox**: Mozilla's Windows ARM64 installer, downloaded on the first `dpm-vm --windows firefox` and installed
  silently as `~\firefox`. Its prefs are the macOS ones; enterprise roots reads the Windows store, which holds WARP's.
- **Copies** go as a tar over `scp` (the guest has no rsync): the extension builds into `~\ext` and `~\ext-firefox`.
- **Keep-active** taps Ctrl: five Shift taps open Windows' Sticky Keys prompt.
- **Restarts** stop the browser by force, so Chrome starts with `--hide-crash-restore-bubble` and Firefox without its
  session restore.
- **RDM's options.** RDM keeps them beside its exe, in the worktree on this Mac. When the base holds
  `~\dpm-rdm-config` (the optional step below), `up` sets `RDM_CONFIG_PATH` to it in that VM before it starts RDM
  (not with `--no-rdm`), so RDM's side of the pairing comes from the base like the browsers' side; other products'
  VMs keep the worktree's options.

Without the optional step, each new VM starts on fresh profiles in HTTP mode. **Pair** each browser with RDM: Settings >
Remote Desktop Manager > Advanced > Communication mode = **Native messaging**, then popup > Remote Desktop Manager >
Associate and **Yes** in RDM (over VNC). Paired when the popup opens on RDM's workspace with no Associate step.

## Optional setup step: add the DPM pieces to your base image

Every VM is a clone of the toolkit's `base` image. Without this step, `dpm-vm` works on the toolkit's plain base (with
RDM warmed: [vm-setup-macos.md](../../../references/vm-setup-macos.md) steps 1 to 4, and section 5 behind WARP;
[vm-setup-linux.md](../../../references/vm-setup-linux.md)) and sets up what it needs in each new VM:
- macOS: it copies Chrome for Testing in from the Mac (Playwright's build, or `DPM_CFT_DIR`), and Firefox on the
  first `dpm-vm firefox`;
- Linux: it runs `linux-guest-setup.sh` on the VM when `DPM_CFT_DIR` names a linux-arm64 Chrome for Testing (below),
  and Chrome's first start asks for a keyring password: leave it blank, then Continue. On the first `dpm-vm firefox`
  it downloads Mozilla's Linux ARM64 Firefox on the Mac (or takes `DPM_FIREFOX_TARBALL`) and unpacks it as `~/firefox`;
- every new VM starts on fresh browser profiles: set the extension's communication mode to Native messaging and
  associate it with RDM once per VM (popup > Remote Desktop Manager > Associate, then Yes in RDM).

The step below puts those pieces in `base` instead, so every VM starts with them: no copy, no pairing. It is optional
and only worth it if you run DPM VMs often. It changes what **every** VM cloned from your `base` starts with, for any
product: an RDM VM is then already paired with the browsers, and on Linux starts with the seeded `~/.rdm`. Keep a copy
of the plain base first (`TART_HOME=$H/tart tart clone base base-plain`: an APFS clone, it costs no disk until one of
them changes), and redo the step after a macOS update of `base`. A DPM layer on top of `base` would avoid both
(vm-toolkit GAPS.md V109). `H=<vm root>/macos` (or `/linux`); the guest's account is `admin`, password `admin` (the
vanilla image's).

To work in `base` itself: `TART_HOME=$H/tart tart run base &` (a window; `--no-graphics --vnc-experimental` for VNC
only), `IP=$(TART_HOME=$H/tart tart ip base)`, SSH with `-i $H/id_ed25519 admin@$IP`. Answer prompts in it over VNC.
Quit apps cleanly before shutting it down (RDM: Cmd+Q, Yes; Chrome: CDP `Browser.close`; Firefox: quit), then
`tart stop base` or Apple menu > Shut Down. Check on a fresh `dpm-vm up` after each change.

### macOS

| What | How | Why |
|---|---|---|
| Chrome for Testing in `~/cft` | `rsync -a ~/Library/Caches/ms-playwright/chromium-<n>/chrome-mac-arm64/ admin@$IP:cft/` (Playwright's build on the Mac: `npx playwright install chromium` in `DPMBrowserExtension/`) | branded Chrome ignores `--load-extension` |
| `~/cft-profile`: extension pinned, Settings > Remote Desktop Manager > Advanced > Communication mode = **Native messaging**, RDM associated | in `base`: RDM fully loaded (Quick start shown, no dialog), then `dpm-vm`'s Chrome on that profile (`DPM_VM_DIR=<a folder whose vm/vm.env points at base's IP> dpm-vm chrome`, or the flags of step 6 by hand); popup > Remote Desktop Manager > Associate, then **Yes** in RDM within a few seconds | clones open the popup on the RDM workspace with no Associate step. RDM saves its side only once fully loaded: a Yes clicked over a crash-report dialog leaves every clone "Not associated" |
| Firefox in `~/Applications/Firefox.app`, `~/ff-profile` with Native messaging and RDM associated | `dpm-vm firefox` against `base` as above (it copies the Mac's `/Applications/Firefox.app` the first time), then the same Settings and Associate steps (RDM asks "Client Name: Firefox") | the temporary add-on goes at each restart, its `storage.local` (settings, pairing) stays |
| Safari remote automation | `echo admin \| sudo -S safaridriver --enable`, then quit and reopen Safari | `dpm-vm safari` runs it in each VM too; it was found off after the macOS 26 to 27 upgrade |
| DPM desktop's probe and its grants | [../dpm-desktop/README.md](../dpm-desktop/README.md), one-time setup | shared with DPM desktop's launcher |

Not part of this step, so each VM asks once: Safari's dev extension enabled with "Always Allow on Every Website"
(`dpm-vm safari` opens the settings; [safari/README.md](safari/README.md)).

After a macOS upgrade of `base` ([vm-setup-macos.md](../../../references/vm-setup-macos.md), "A bigger disk, and a newer
macOS in base"), all of the above survived 26.6.2 to 27.2.1, but check Safari's remote automation and the probe's
grants.

### Windows

| What | How | Why |
|---|---|---|
| Chrome for Testing in `~\cft`, `~\cft-profile` (pinned, Native messaging, associated) | from a clone, below | no download in each VM; clones open the popup on the RDM workspace |
| Firefox in `~\firefox`, `~\ff-profile` (Native messaging, associated) | from a clone, below | no install in each VM; the temporary add-on goes at each restart, its `storage.local` stays |
| RDM's options in `~\dpm-rdm-config` | from a clone, below | RDM's side of the pairing; `dpm-vm` points RDM there (`RDM_CONFIG_PATH`) only when the folder exists |

1. **In a clone**: `dpm-vm --windows up` and `dpm-vm --windows firefox`.
2. **RDM's options**: copy the worktree's (`RDM/Windows/RemoteDesktopManager/Program/bin/Debug/net10.0-windows*/`
   `RemoteDesktopManager.*` except the `.exe`, `.dll` and `.json` files, plus `RemoteDesktopManagerLayout.*.xml`) into
   `~\dpm-rdm-config`, set the user variable `RDM_CONFIG_PATH` to it, then start RDM again
   (`vmt guest <vm dir> app launch`) and Chrome (`dpm-vm --windows chrome`).
3. **Pair** both browsers, as at the end of How it works > Windows.
4. **Pack**: close the browsers and RDM cleanly from the desktop session (Chrome: CDP `Browser.close`; Firefox and RDM:
   their window's close, then RDM's Exit), delete the browsers' caches, and `tar.exe -cf` the five folders. Then
   `dpm-vm --windows down`.
5. **Into `base`**: stop every Windows VM, `chmod u+w` on `base.qcow2` and `vars.base.fd`,
   `golden/start.sh <worktree> --headless`, scp the tar in and `tar.exe -xf` it in `rdmtest`'s home,
   `shutdown /s /t 0`, and `chmod a-w` again ([vm-setup.md](../../../references/vm-setup.md), step 4). `RDM_CONFIG_PATH`
   stays unset in `base`: `dpm-vm` sets it in each clone.

Done when a new `dpm-vm --windows up` prints "RDM options: ~\dpm-rdm-config (from the base)" and both popups open on
RDM's workspace with no Associate step.

### Linux

| What | How | Why |
|---|---|---|
| The WARP root in the system store | the toolkit's base does it from `<vm root>/trust/` ([vm-setup-linux.md](../../../references/vm-setup-linux.md)) | curl, apt, RDM's .NET |
| The same roots in NSS, Chrome for Testing in `~/cft`, an AppArmor profile for it | `linux-guest-setup.sh $IP <CfT folder>`, on `base` (or on a clone first, to try it) | Chrome on Linux reads only the user's NSS store; Ubuntu 24.04 blocks the user namespaces its sandbox needs ("No usable sandbox!"), and the profile keeps the sandbox on |
| Chrome for Testing for linux-arm64 | Google publishes none; Playwright does. From `DPMBrowserExtension/` on the Mac: `NODE_EXTRA_CA_CERTS=<vm root>/trust/<root>.pem PLAYWRIGHT_BROWSERS_PATH=/tmp/pw PLAYWRIGHT_HOST_PLATFORM_OVERRIDE=ubuntu24.04-arm64 node node_modules/playwright-core/cli.js install chromium`; the folder is `/tmp/pw/chromium-<n>/chrome-linux-arm64` | |
| Firefox in `~/firefox` | `dpm-vm --linux firefox` against `base` (it downloads Mozilla's Linux ARM64 build the first time) | each start writes a policy into `~/firefox/distribution` that installs the system store's roots (WARP's), and sets Firefox's own proxy to the Mac's: Linux has no VM-wide proxy |
| An unencrypted default keyring | on Chrome's first start in `base`: "Choose password for new keyring", blank, then Continue on "Store passwords unencrypted?" | otherwise every clone asks; RDM uses libsecret too |
| `~/cft-profile` (pinned, Native messaging, associated) and RDM's side (`~/.rdm`) | as on macOS, from a clone: `dpm-vm --linux up`, the Settings and Associate steps (real clicks: `vmt guest <dir> app click`), Chrome closed with CDP `Browser.close`, RDM with its X and Exit; then `tar` `~/cft-profile`, `~/.rdm` and `~/.local/share/keyrings` from the clone and unpack them in `base` (`tart run --no-graphics base`, then `sudo shutdown -h now`) | clones open the popup on the RDM workspace |
| DPM desktop's probe and accessibility switch | [../dpm-desktop/README.md](../dpm-desktop/README.md), Linux | |

Not part of this step, so each VM needs it for a Devolutions Server sign-in in RDM: Chrome for Testing as the default
browser (`~/.local/share/applications/cft.desktop` with `Exec=/home/admin/cft/chrome --user-data-dir=/home/admin/cft-profile %U`
and the http, https and text/html MIME types, then `xdg-settings set default-web-browser cft.desktop`): the sign-in page
then opens as a tab of the running Chrome. `xdg-utils` itself is in the toolkit's base.

## When something goes wrong

| Symptom | Cause, and what to do |
|---|---|
| HTTPS errors in the VM (`ERR_CERT_AUTHORITY_INVALID`) | WARP's root isn't trusted in `base` (vm-setup-macos.md section 5; on Linux also NSS: `linux-guest-setup.sh`) |
| github.com or devolutions.net time out | the proxy tunnel is down (`dpm-vm status`): `dpm-vm up` restarts it |
| "Manifest is not valid JSON. Can't read file." | Chrome loaded the build from the share mid-rebuild; `dpm-vm chrome` copies it to the VM's disk |
| Windows: "no desktop session for rdmtest" | autologon stopped at the sign-in screen: `vmt guest <dir> app shot` shows where; `dpm-vm --windows down`, then `up` |
| A workspace signs out right after sign-in (telemetry `IdleTimeout`) | the keep-active loop isn't running (`dpm-vm status`, `active`): `dpm-vm keep-active` |
| The popup says "Not associated" on a fresh VM | without the optional base step, associate once per VM. With it: the first open right after `up` races RDM's start, open it again; every time, the association in `base` was lost (redo it with RDM fully loaded) |
| "native messaging host could not reach Remote Desktop Manager" | Windows, in the first minute or two after `up`: RDM is still starting, open the popup again. Otherwise RDM isn't running (a crash dialog?): look with `dpm-vm show`, then `dpm-vm up` again |
| The extension's service worker isn't found | Chrome stops it ~30 s after the last CDP client leaves; the automation opens the popup page to wake it |
| `chrome.action.openPopup()`: "Could not find an active browser window" | Chrome isn't in front (RDM is, or Chrome is minimized): focus it, or click its dock icon over VNC on Linux, and retry |
| A Playwright session doesn't see the toolbar popup | it opened after the connection: connect again |
| Keys or clicks go nowhere | a dialog in the VM has the focus: `dpm-vm show` and answer it |
| The VM is gone after a while | it was not started by `dpm-vm up` (no `--keep`): the toolkit powers off idle VMs, and the next command boots a new clone |
| An `osascript` over `dpm-vm ssh` hangs | it waits on a hidden Automation prompt in the VM: never script another app over SSH |
| Copying a Chrome profile breaks the extension's worker | `Service Worker/ScriptCache` was left out: copy the profile whole |
| Safari | [safari/README.md](safari/README.md), Troubleshooting |
