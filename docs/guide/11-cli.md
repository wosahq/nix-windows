---
title: Command line
group: Reference
summary: Every nix-windows command and flag.
---

# Command line

`nix-windows` works from PowerShell, and `nix-windows.cmd` from cmd.exe.

| Command | What it does |
| --- | --- |
| `nix-windows init` | Write a starter configuration, unless one exists |
| `nix-windows doctor` | Check nova-nix, Developer Mode, winget and the configuration |
| `nix-windows build` | Evaluate and summarise the plan; changes nothing |
| `nix-windows switch` | Evaluate, record a new generation, apply it |
| `nix-windows switch -DryRun` | List every change without making any |
| `nix-windows generations` | List generations, marking the current one |
| `nix-windows rollback` | Apply the previous generation again |
| `nix-windows switch-generation N` | Apply generation N again |
| `nix-windows plan` | Print the current plan as JSON |
| `nix-windows displays` | List monitors, their mode, and every mode they support |
| `nix-windows gc` | Delete old generations, then `nova-nix store gc` |
| `nix-windows docs` | Regenerate the option reference and rebuild this site |
| `nix-windows flake init [DIR]` | Write a flake.nix and configuration.nix (default DIR `%APPDATA%\nix-windows`) |
| `nix-windows flake lock` | Lock the inputs `flake.lock` doesn't have yet |
| `nix-windows flake update [NAME]` | Lock every input again, or only `NAME` |
| `nix-windows flake show` | List the flake's `windowsConfigurations` |

## Flags

| Flag | Meaning |
| --- | --- |
| `-Config PATH` | Use this configuration instead of `%APPDATA%\nix-windows\configuration.nix` |
| `-Flake REF` | Use a flake's `windowsConfigurations`: `DIR#NAME`, `DIR`, or `github:me/repo#NAME` |
| `-OverrideInput NAME=DIR` | Use a local directory for a flake input (comma-separate several) |
| `-DryRun` | Print changes instead of making them |
| `-NoElevate` | Skip machine-wide changes instead of asking for UAC |
| `-NoRestartExplorer` | Don't restart Explorer after Explorer/taskbar changes |

## Environment variables

| Variable | Meaning |
| --- | --- |
| `NIXWIN_CONFIG` | The configuration file (a full path on `C:`) |
| `NIXWIN_FLAKE` | The flake to use, as for `-Flake` |
| `GITHUB_TOKEN` | Used when locking GitHub inputs, against the API's rate limit |
| `NIXWIN_STATE` | Where generations and state live (default `%LOCALAPPDATA%\nix-windows`) |
| `NIXWIN_NOVA_NIX` | The nova-nix.exe to use |
| `NIXWIN_STORE_DRIVE` | The drive of the Nix store (default `C:`) |

## Files

| Path | What it holds |
| --- | --- |
| `%APPDATA%\nix-windows\configuration.nix` | Your configuration |
| `%APPDATA%\nix-windows\flake.nix`, `flake.lock` | Your flake, used when it's there |
| `%LOCALAPPDATA%\nix-windows\generations\` | One plan per generation |
| `%LOCALAPPDATA%\nix-windows\state.json` | What nix-windows changed, and the values before |
| `%LOCALAPPDATA%\nix-windows\gcroots\` | GC roots for `nix.packages` |
| `%LOCALAPPDATA%\nix-windows\last-elevated.log` | Output of the last elevated run |
