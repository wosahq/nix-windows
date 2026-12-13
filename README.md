# nix-windows

Declarative Windows configuration with **native Nix**: no WSL, no Cygwin.
It works like nix-darwin, but for Windows: you describe the machine in a
`configuration.nix`, and `nix-windows switch` makes it so. Settings you remove
are put back the way they were, and every switch is a generation you can roll
back to.

```
configuration.nix ──► nova-nix (native Nix evaluator, NixOS module system)
                          │
                          ▼
                      plan (JSON) ──► activator (PowerShell)
                                         ├─ winget apps
                                         ├─ nix packages → C:\nix\store → PATH
                                         ├─ registry / Windows settings
                                         ├─ environment variables / PATH
                                         ├─ dotfiles, PowerShell profile
                                         └─ services, optional features (UAC)
```

## How Nix runs on Windows here

Upstream Nix doesn't run natively on Windows yet; its MinGW port is
evaluation-only work in progress. nix-windows uses
[**nova-nix**](https://github.com/Novavero-AI/nova-nix), an independent Nix
implementation that runs natively on Windows. It provides:

- the Nix language and `builtins`; it evaluates nixpkgs, with derivation
  paths matching upstream's
- a store at `C:\nix\store`, builds, and a binary cache
  ([cache.novavero.ai](https://cache.novavero.ai)) for Windows packages
- [nova-pkgs](https://github.com/Novavero-AI/nova-pkgs), a native Windows
  package set bootstrapped from source (it's still small: GNU Hello, Rust and
  toolchains)

The module system is the real one: nixpkgs' `lib` (`lib.evalModules`), vendored
under `lib/nixpkgs-lib` at `nixos-26.11` (see `lib/nixpkgs-lib/PIN`). Options,
types, `mkIf`, `mkMerge`, `mkForce`, `imports` and assertions all work as they
do in NixOS.

nova-nix is experimental (no `nix flake` of its own, Windows builds aren't
sandboxed), so
for now most apps come from winget and nova-nix handles evaluation and the
packages nova-pkgs has.

## Install

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

The installer downloads nova-nix, checks it against the release's SHA256SUMS,
puts it and `bin\` on your user PATH, and writes a starter configuration to
`%APPDATA%\nix-windows\configuration.nix`. It doesn't need Administrator.
nova-nix needs **Developer Mode** to create symlinks in the store. You can turn
it on through the configuration with `windows.defaults.system.developerMode = true;`.

## Use

```powershell
nix-windows doctor             # check the setup
nix-windows switch -DryRun     # show what would change
nix-windows switch             # apply (asks UAC once if anything machine-wide changed)
nix-windows generations        # list generations
nix-windows rollback           # apply the previous generation again
nix-windows switch-generation 3
nix-windows build              # evaluate only, and summarise the plan
nix-windows plan               # print the current plan as JSON
nix-windows gc                 # delete old generations + nova-nix store gc
nix-windows displays           # list monitors and the modes they support
nix-windows docs               # regenerate the option reference and the docs site
```

Options: `-Config PATH`, `-Flake REF`, `-OverrideInput NAME=DIR`, `-DryRun`,
`-NoElevate` (skip machine-wide parts), `-NoRestartExplorer`.

## Flakes

nova-nix has no `nix flake` command, so nix-windows reads flakes itself: it
locks inputs into a standard `flake.lock`, fetches them, and calls each
flake's `outputs`, much as Nix does.

```powershell
nix-windows flake init                     # flake.nix + configuration.nix in %APPDATA%\nix-windows
nix-windows switch                         # windowsConfigurations.<computer name>, or the only one
nix-windows switch -Flake C:\dotfiles#laptop
nix-windows switch -Flake github:me/dotfiles#laptop
nix-windows flake lock                     # lock new inputs
nix-windows flake update [NAME]            # move inputs to their newest revision
nix-windows flake show                     # list windowsConfigurations
```

```nix
{
  inputs.nix-windows.url = "github:wosahq/nix-windows";
  outputs = { nix-windows, ... }@inputs: {
    windowsConfigurations.laptop = nix-windows.lib.windowsSystem {
      modules = [ ./configuration.nix ];
      specialArgs = { inherit inputs; };
    };
  };
}
```

Supported inputs: `github:`, `gitlab:`, `sourcehut:`, `git+…`, `path:` and
tarballs, with `follows` and `flake = false`. A lock written by upstream Nix
works too, and its `narHash` pins are checked.

## Options

See `examples/configuration.nix` for a full example, and the **docs site**
(`docs/site/index.html`, it works straight from disk) for every option with search.

| Option | What it does |
| --- | --- |
| `windows.winget.packages` | Apps, as winget ids or `{ id; version; scope; source; override; extraArgs; }` |
| `windows.winget.cleanup` | `"uninstall"` removes apps nix-windows installed once you remove them from the list |
| `windows.winget.upgrade` | Upgrade unpinned apps on every switch |
| `nix.packages` | `<nova-pkgs>` attributes (or `{ attr; file; }`) built into `C:\nix\store`, with `bin\` on PATH and GC-rooted |
| `nix.settings` | nova-nix's `nix.conf` (written as UTF-8 without a BOM, as nova-nix requires) |
| `windows.defaults.taskbar.*` | The dock: pinned apps, auto-hide, alignment, multi-monitor taskbars, clock seconds, widgets, Copilot, End task |
| `windows.defaults.*` | Explorer, Start, theme and accent colour, snap and Alt+Tab, virtual desktops, animations, privacy, keyboard, mouse and cursor size, Developer Mode, long paths, sudo |
| `display.*` | Wallpaper, per-monitor resolution, refresh rate, rotation and layout, scaling, text size, screen saver, lock screen |
| `power.*` | Power plan, screen-off, sleep and hibernate timers, lid and buttons, brightness, hibernation |
| `windows.registry` | Any registry value: ints and bools are DWORDs, strings REG_SZ, lists REG_MULTI_SZ; `nwLib.reg.{qword,expandString,binary,delete,deleteKey}` |
| `environment.variables` / `systemVariables` | User / machine environment variables (`null` unsets) |
| `environment.path` / `systemPath` | PATH entries (`~` and `%VARS%` are kept as they are) |
| `windows.files."<target>"` | Dotfiles from `text` or `source` (file or directory); `~`, `%VARS%` and `%DOCUMENTS%` work in targets |
| `programs.powershell` | A managed block in both PowerShell profiles: `aliases`, `sessionVariables`, `profileExtra` |
| `windows.services.<name>` | `startup` and `state` of a service |
| `windows.optionalFeatures` / `capabilities` | Turn Windows features and capabilities on or off |
| `system.activationScripts.<name>` | Your own idempotent PowerShell, run `pre` or `post`, optionally `elevated` |

Modules get `nwLib` (helpers from `lib/nix-windows.nix`) as an argument, and
can `imports = [ ./other.nix ];` like any NixOS module.

## What "declarative" means here

nix-windows records what it changes in `%LOCALAPPDATA%\nix-windows\state.json`:

- **Registry values and environment variables**: the value before the first
  change. When you remove a setting from the configuration, the old value comes
  back, or the value is deleted if there was none, along with any keys
  nix-windows created.
- **PATH**: only the entries nix-windows added are moved or removed. Your own
  entries stay where they are.
- **Files**: a file that was already there is moved to `*.nixwin-backup` and
  put back later. A managed file you edited by hand is never deleted silently.
- **winget**: it only uninstalls (with `cleanup = "uninstall"`) apps it
  installed itself.
- **Services**: the original startup type comes back.

Not undone: `deleteKey`, optional features and capabilities, and activation
scripts. Those apply in one direction only.

Generations are plain plan files in `%LOCALAPPDATA%\nix-windows\generations`;
a rollback re-applies one without evaluating again.

## Layout

```
flake.nix                the flake: lib.windowsSystem, templates, an example configuration
default.nix              evaluate a configuration.nix (non-flake entry)
eval-plan.nix            what the CLI evaluates for -Config
eval-flake.nix           what the CLI evaluates for -Flake (and for locking)
lib/eval-config.nix      windowsSystem: evalModules + assertions + the plan
lib/flake.nix            flake evaluation from flake.lock (nova-nix has no getFlake)
lib/flake-fetch.nix      fetches a locked input
templates/default/       the flake `nix-windows flake init` writes
modules/                 the option modules (module-list.nix lists them)
lib/nix-windows.nix      nwLib helpers
lib/nixpkgs-lib/         vendored nixpkgs lib (module system)
bin/nix-windows.ps1      CLI + activator (Windows PowerShell 5.1 and pwsh)
bin/nix-windows.cmd      shim for cmd.exe
docs/guide/*.md          guides; docs/options.nix generates docs/options.json
docs/build.mjs           builds docs/site/data.js (node docs/build.mjs)
docs/site/               the searchable docs website
install.ps1              installs nova-nix and puts nix-windows on PATH
examples/                starter configuration
```

## Limits

- The configuration must be on `C:` (the store's drive): nova-nix reads
  drive-less paths such as `/Users/me/...` there.
- A pinned winget `version` is used at install time; nix-windows doesn't
  downgrade an app that's already installed.
- Flake locks written by nix-windows pin revisions but have no `narHash`;
  the flake registry only knows `nixpkgs` and `flake-utils`.
