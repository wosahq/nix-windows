---
title: Getting started
group: Start here
summary: Install native Nix, write a configuration, switch.
---

# Getting started

nix-windows manages a Windows PC from one `configuration.nix`: apps, settings,
the taskbar, screens, power, dotfiles and services. You edit the file and run
`nix-windows switch`. Everything you remove from the file goes back to how it
was, and every switch is a generation you can roll back to.

It runs on **native Nix**, with no WSL and no Cygwin. Evaluation goes through
[nova-nix](https://github.com/Novavero-AI/nova-nix), a Nix implementation that
runs natively on Windows with a store at `C:\nix\store`.

## 1. Install

From a clone of the repository, in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

The installer:

- downloads the latest nova-nix release and checks it against the release's `SHA256SUMS`
- unpacks it to `%LOCALAPPDATA%\Programs\nova-nix-windows-x64`
- adds nova-nix and nix-windows' `bin` folder to your user `PATH`
- writes a starter configuration to `%APPDATA%\nix-windows\configuration.nix`

It doesn't need Administrator. Open a new terminal afterwards so the new
`PATH` applies.

> **Developer Mode.** nova-nix creates symlinks in its store, which Windows only
> allows in Developer Mode or an elevated shell. Turn it on in
> Settings > System > For developers, or let nix-windows do it with
> `windows.defaults.system.developerMode = true;`.

## 2. Check the setup

```powershell
nix-windows doctor
```

`doctor` checks that nova-nix is installed and evaluates, and that Developer
Mode, winget and your configuration file are in place.

## 3. Edit your configuration

Open `%APPDATA%\nix-windows\configuration.nix`. It's an ordinary NixOS-style
module:

```nix
{ config, lib, nwLib, ... }:
{
  windows.defaults = {
    explorer.showFileExtensions = true;
    taskbar.alignment = "left";
    theme.mode = "dark";
  };

  windows.winget.packages = [ "Git.Git" "Microsoft.VisualStudioCode" ];

  windows.files."~/.gitconfig".text = ''
    [init]
      defaultBranch = main
  '';
}
```

## 4. Preview, then apply

```powershell
nix-windows switch -DryRun   # list every change, make none
nix-windows switch           # apply it
```

A switch evaluates the configuration, saves the result as a new **generation**,
and applies it. If anything needs Administrator (machine-wide registry keys,
services, optional features, the taskbar pin policy), you get one UAC prompt
for that part.

## 5. Change your mind

```powershell
nix-windows generations      # list generations
nix-windows rollback         # apply the previous one again
```

Or delete a line from the configuration and switch again: nix-windows puts
that setting back the way it found it.
