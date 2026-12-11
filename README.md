# skills-marketplace (personal, experimental)

Claude Code plugins that are still experimental. They follow the layout of
[Devolutions/skills-marketplace](https://github.com/Devolutions/skills-marketplace), so a plugin graduates there by copying
its folder and its entry in `.claude-plugin/marketplace.json`.

## Install

```
/plugin marketplace add xfortin-devolutions/skills-marketplace
/plugin install vm-toolkit@xfortin-skills-marketplace
/plugin install factory-toolkit@xfortin-skills-marketplace
/plugin install weekly-update@xfortin-skills-marketplace
/plugin install release-backport@xfortin-skills-marketplace
```

`factory-toolkit` needs `vm-toolkit`; the others work on their own.

Restart Claude Code. The repository is private: you need read access to it.

## Plugins

### vm-toolkit (0.x, experimental)

The `vm` skill and an MCP server (`vm`): throwaway VMs of the OS a product ships on (Windows on QEMU, macOS on tart),
cloned per use from a golden image, sharing a worktree live (`R:` on Windows). Build on the Mac (in the guest only as a
last resort), test in the guest, launch the app in its desktop, take screenshots and drive it, apply test data, open it in Screen Sharing. `vmt dashboard` shows what the VMs keep on the
Mac (running VMs, checkpoints, VM folders, images) and cleans it up from a browser. The factory runs its loop on it; any agent can use
it too (the MCP server for other harnesses, e.g. a FleetView agent).

- **Product definitions:** what each product is and how its VM builds, tests and launches it (`product.sh`,
  `targets/<os>/` scripts, optional VM layer): the repo's `.vm/`, else bundled in
  [`skills/vm/projects/`](plugins/vm-toolkit/skills/vm/projects/), picked by the repo's `origin`. Today: Devolutions/RDM
  (RDM on Windows and macOS, Devolutions Console on Windows). Contract:
  [references/products.md](plugins/vm-toolkit/skills/vm/references/products.md).
- **DPM launchers:** DPM desktop (`dpm-desktop-vm`, driven over its accessibility tree) and the DPM browser extension
  with RDM (`dpm-vm`: Chrome, Firefox and Safari in the VM, tunnelled to the Mac's automation), in
  [`projects/devolutions-rdm/`](plugins/vm-toolkit/skills/vm/projects/devolutions-rdm/); setup and use in each folder's
  README.md.
- **Per machine:** `~/.vm-toolkit/config.sh` (VM root, CPUs, RAM, slots, building on the Mac) and the golden VM image
  ([references/vm-setup.md](plugins/vm-toolkit/skills/vm/references/vm-setup.md); macOS:
  [references/vm-setup-macos.md](plugins/vm-toolkit/skills/vm/references/vm-setup-macos.md)).
- [GAPS.md](plugins/vm-toolkit/GAPS.md): what the VMs still lack.

### factory-toolkit (0.x, experimental)

The `factory` skill: turns a Jira ticket into an agent-ready spec with a red oracle, then runs an unattended loop
(builder in its own worktree, the runner's own verify, a read-only reviewer, blind runtime QA in a throwaway VM, then a
blind exploratory QA that tours the change and re-tries its findings on the base build) and hands back to a human judge. Every test runs in a QEMU VM of the target OS (vm-toolkit's), and so does the build, unless the product cross-compiles
(unless the machine opts out, `VM_HOST_BUILD=no`): then it builds on the Mac and the VMs only test and run.

- **Engine (this plugin):** the runner, prompts, templates, the reviewer's and QA agent's system prompts, and
  [GAPS.md](plugins/factory-toolkit/GAPS.md), what the loop still lacks.
- **Projects (for now, in this plugin):** each supported repo's `config.sh` and one profile per product
  (`profiles/<name>/`: `profile.sh`, `reviewer.md`: the factory's settings on top of vm-toolkit's product definition),
  in [`skills/factory/projects/`](plugins/factory-toolkit/skills/factory/projects/README.md), picked by the repo's
  `origin`. Today: Devolutions/RDM (RDM and Devolutions Console, on Windows). Nothing is committed to the product repo
  except each ticket's spec, on the ticket's own branch. Once a team adopts the factory, its project moves to the repo's
  `.factory/`, which then wins. Ask the skill to "set up a profile for <product>"; the contract is
  [references/profiles.md](plugins/factory-toolkit/skills/factory/references/profiles.md).
- **Dashboard:** `factory.sh dashboard` (or ask the skill "show me the dashboard") opens a live local page of the runs:
  each run's pipeline, what the running agent is doing, the builder's changes, QA screenshots as they're taken.
- **Per machine:** `~/.factory/config.sh` (budget overrides, the size table), on top of vm-toolkit's.

### release-backport (0.x, experimental)

The `backport` skill: give it merged commits or PRs and the versions to backport them to (`#24914 to 2027.1`), and it
cherry-picks each one on its own (`-x`) in a throwaway worktree beside the repo, dry-run first. It names the master
commits behind a conflict (most are master-only neighbours or a CI reordering, not a dependency), builds and tests, and
pushes only once the user says so. Then it moves each ticket's Jira fix version from master's next line to the release's
earliest unreleased version. It can also list your master commits a release branch still lacks.

- **Scripts:** `missing.sh` (what a release branch lacks), `pick.sh` (dry-run or apply).
- **Per repo:** how to build and test, and its CI quirks, in
  [`references/`](plugins/release-backport/skills/backport/references/) (today `devolutions-rdm.md`).

Requirements for factory-toolkit and vm-toolkit: macOS on Apple silicon, QEMU, `claude`, `git`, `jq`, `perl`, `python3`; a Windows 11 ARM64 ISO for the
golden image.

### weekly-update (0.x, experimental)

The `weekly-update` skill: drafts the Slack post that goes with a weekly video. It reads the author's last post in the
channel to find the window and what was already reported, gathers the PRs merged or open since then (`gh search prs`
across the GitHub org), and writes one line per ticket with both the Jira ticket and the PR linked, grouped by product
in the style of the previous posts. The result is saved as a Slack draft in the channel, never sent.

- **Per machine:** `~/.claude/weekly-update.json` (`channel`, `githubOrg`, `jira`); the skill asks and offers to save it
  the first time.
- Needs the Slack connector and an authenticated `gh`.
