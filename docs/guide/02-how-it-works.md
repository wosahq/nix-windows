---
title: How it works
group: Start here
summary: nova-nix, the module system, the plan, the activator, generations.
---

# How it works

A switch goes through four stages:

1. **Evaluate.** nova-nix evaluates your configuration with the NixOS module
   system: nixpkgs' own `lib.evalModules`, vendored in `lib/nixpkgs-lib`.
   Options, types, `mkIf`, `mkMerge`, `mkForce`, `imports` and assertions all
   behave as they do in NixOS.
2. **Plan.** The modules turn your options into a *plan*: plain data listing
   registry values, files, packages, display modes and so on. It's printed as
   JSON (`nix-windows plan` shows the current one).
3. **Record.** The plan is saved as generation *N* in
   `%LOCALAPPDATA%\nix-windows\generations\N.json`.
4. **Activate.** The PowerShell activator compares the plan with the machine
   and with what it recorded earlier, and makes only the differences.

## Native Nix on Windows

Upstream Nix doesn't run natively on Windows yet; its MinGW port is still
evaluation-only work in progress. nix-windows uses **nova-nix**, a separate
implementation that does:

- the Nix language and `builtins`; nixpkgs evaluates, with derivation paths
  matching upstream's
- a content-addressed store at `C:\nix\store`, builds, and garbage collection
- a binary cache of Windows packages ([cache.novavero.ai](https://cache.novavero.ai))
- [nova-pkgs](https://github.com/Novavero-AI/nova-pkgs), a Windows package set
  bootstrapped from source

nova-nix is young: it has no `nix flake` command (nix-windows reads flakes itself), and Windows builds aren't sandboxed.
That's why apps come from winget for now, and `nix.packages` covers what
nova-pkgs builds.

## Undo, not just apply

The activator keeps a record in `%LOCALAPPDATA%\nix-windows\state.json` of
everything it changed, and what was there before:

| What | When it leaves the configuration |
| --- | --- |
| Registry values, environment variables | The old value comes back; if there was none, the value is deleted, along with keys nix-windows created |
| PATH entries | Only entries nix-windows added are removed; yours stay where they are |
| Files | Deleted unless you edited them; a file nix-windows replaced comes back from `*.nixwin-backup` |
| Wallpaper, display modes, power settings | The previous picture, mode or value comes back |
| winget apps | Uninstalled only with `cleanup = "uninstall"`, and only if nix-windows installed them |
| Services | The original startup type comes back |

A few things only go one way: `nwLib.reg.deleteKey`, optional features and
capabilities, and activation scripts.

## Elevation

Settings in `HKCU` are yours, so a normal shell can change them. Anything
machine-wide (HKLM, `HKCU\Software\Policies`, services, features, hibernation)
needs Administrator. The activator does the user part first, then starts an
elevated copy of itself for the rest, which asks for UAC once. `-NoElevate`
skips that part, and a `-DryRun` never elevates.

## Taking effect

Some settings need a nudge to apply. The activator does what it can:

- **Explorer and taskbar** settings: it restarts Explorer (skip with `-NoRestartExplorer`).
- **Environment variables**: it broadcasts the change; open a new terminal to see it.
- **Pointer size**: it reloads cursors.
- **Wallpaper**: it applies the picture through `SystemParametersInfo`.
- **Scaling, animations, keyboard and mouse**: these take effect after you sign out; it tells you when.
