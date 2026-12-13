---
title: Writing modules
group: Going further
summary: Split your configuration, declare your own options, use nwLib.
---

# Writing modules

A configuration is a NixOS-style module, so it can import others and declare
its own options.

## Split the configuration

```nix
# configuration.nix
{
  imports = [
    ./desktop.nix
    ./dev-tools.nix
    ./work.nix
  ];
}
```

## Your own options

```nix
# gaming.nix
{ config, lib, ... }:
let cfg = config.my.gaming; in
{
  options.my.gaming.enable = lib.mkEnableOption "the gaming setup";

  config = lib.mkIf cfg.enable {
    windows.winget.packages = [ "Valve.Steam" "Discord.Discord" ];
    power.plan = "highPerformance";
    windows.defaults.effects.animations = false;
    display.monitors.primary.refreshRate = 144;
  };
}
```

```nix
# configuration.nix
{ imports = [ ./gaming.nix ]; my.gaming.enable = true; }
```

## Overriding

Priorities work as in NixOS:

```nix
windows.defaults.theme.mode = lib.mkForce "light";
windows.winget.packages = lib.mkAfter [ "7zip.7zip" ];
```

## nwLib

Modules get `nwLib`, nix-windows' helpers:

| Helper | What it does |
| --- | --- |
| `nwLib.reg.dword n`, `qword`, `string`, `expandString`, `multiString`, `binary` | A typed registry value |
| `nwLib.reg.patchBytes offset [ bytes ]` | Change bytes inside an existing binary value |
| `nwLib.reg.delete`, `nwLib.reg.deleteKey` | Make sure a value or key is absent |
| `nwLib.regSet value key name f extra` | A `windows.registryEntries` item when `value` isn't null |
| `nwLib.colorABGR "#RRGGBB"`, `colorARGB alpha c`, `colorRGBString c` | Colours in Windows' layouts |
| `nwLib.winPath p` | A path with forward slashes turned into backslashes |

## Pinning other Nix code

The easiest way is a flake (see Flakes). Without one, pin with a hash:

```nix
let
  mylib = builtins.fetchTarball {
    url = "https://example.com/mylib-1.0.tar.gz";
    sha256 = "...";
  };
in { imports = [ "${mylib}/module.nix" ]; }
```
