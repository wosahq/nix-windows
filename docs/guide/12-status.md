---
title: Status and limits
group: Reference
summary: What's tested, what's experimental, and what Windows doesn't let anyone manage.
---

# Status and limits

nix-windows is new, and it runs on a Nix implementation that's newer still.
This is the honest state of things.

## Tested

- Evaluating every module with nova-nix 0.14: a configuration that sets
  options from every module, `imports`, `mkIf`, `mkMerge`, `mkForce`,
  `mkAfter`, custom options, assertions and "did you mean" errors for typos.
- The option reference, generated from the modules by nova-nix.
- Flakes: locking GitHub inputs with nested flakes, `follows` and
  `flake = false`; re-locking with nothing to change; `flake update`;
  `-OverrideInput`; remote `github:` flakes; `narHash` pins.
- Applying, re-applying (with no changes), undoing and rolling back registry
  values (and the keys they created), binary patches, files and profile
  blocks, from a configuration and from a flake.
- Dry runs over every kind of change, including machine-wide ones.
- Reading monitors and their supported modes (`nix-windows displays`) and
  reading power settings.

## Not yet tested end to end

- Applying display modes, power settings, winget installs, nova-nix builds,
  services and features on a real machine. Dry runs of all of them work.

If something fails, `nix-windows switch -DryRun` shows what would happen,
and the elevated part logs to `%LOCALAPPDATA%\nix-windows\last-elevated.log`.

## Limits of nova-nix

- No `nix flake` command: nix-windows evaluates flakes itself (see Flakes).
- Windows builds aren't sandboxed.
- nova-pkgs is small, so most apps come from winget.
- The configuration has to be on the store's drive (`C:`).

## Limits of Windows

- **Night light** and **HDR** have no stable, documented setting.
- **Per-monitor scaling** uses hardware-specific registry IDs.
- **Taskbar pins** apply through a policy file that Windows reads when
  Explorer starts.
- **Widgets** can only be turned off reliably through a machine policy.
