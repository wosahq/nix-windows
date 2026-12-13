---
title: Status and limits
group: Reference
summary: What's tested, what's experimental, and what Windows doesn't let anyone manage.
---

# Status and limits

nix-windows is new, and it runs on a Nix implementation that's newer still.
This is the honest state of things.

## Tested

- The activator applying, re-applying (with no changes) and undoing
  registry values, binary patches, files and profile blocks.
- Dry runs over every kind of change, including machine-wide ones.
- Reading monitors and their supported modes (`nix-windows displays`) and
  reading power settings.

## Not yet tested end to end

- Evaluating the modules with nova-nix: they're written against nixpkgs' own
  module system, which nova-nix evaluates, but haven't been run through it yet.
- Applying display modes, power settings, winget installs, nova-nix builds,
  services and features on a real machine.

If something fails, `nix-windows switch -DryRun` shows what would happen,
and the elevated part logs to `%LOCALAPPDATA%\nix-windows\last-elevated.log`.

## Limits of nova-nix

- No flakes yet: pin inputs with `fetchTarball` and a hash.
- Windows builds aren't sandboxed.
- nova-pkgs is small, so most apps come from winget.
- The configuration has to be on the store's drive (`C:`).

## Limits of Windows

- **Night light** and **HDR** have no stable, documented setting.
- **Per-monitor scaling** uses hardware-specific registry IDs.
- **Taskbar pins** apply through a policy file that Windows reads when
  Explorer starts.
- **Widgets** can only be turned off reliably through a machine policy.
