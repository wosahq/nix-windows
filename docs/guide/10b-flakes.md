---
title: Flakes
group: Going further
summary: Keep your configuration in a flake with pinned inputs: windowsConfigurations, flake.lock, follows, overrides and remote flakes.
---

# Flakes

nix-windows reads flakes even though nova-nix has no `nix flake` command of
its own. `lib/flake.nix` does what Nix does: it reads `flake.lock`, fetches
each locked input, and calls every flake's `outputs` with its inputs and
`self`. The `nix-windows flake` commands write the lock file.

## Start one

```powershell
nix-windows flake init          # writes flake.nix + configuration.nix to %APPDATA%\nix-windows
nix-windows switch -DryRun      # finds the flake there on its own
nix-windows switch
```

`flake init` takes a directory too: `nix-windows flake init C:\Users\me\dotfiles`.

The flake it writes looks like this:

```nix
{
  inputs = {
    nix-windows.url = "github:wosahq/nix-windows";
  };

  outputs =
    { self, nix-windows, ... }@inputs:
    {
      windowsConfigurations.my-pc = nix-windows.lib.windowsSystem {
        modules = [ ./configuration.nix ];
        specialArgs = { inherit inputs; };
      };
    };
}
```

`flake init` points `nix-windows.url` at the checkout you ran it from
(`path:C:/...`), so it works offline. Change it to a forge URL when you
want to pin a release.

## Pick a configuration

`nix-windows switch` uses the flake named by:

1. `-Flake REF`
2. `$env:NIXWIN_FLAKE`
3. `%APPDATA%\nix-windows`, if it holds a `flake.nix` (and no `-Config` or
   `NIXWIN_CONFIG` says otherwise)

`REF` is `DIR#NAME`. Without `#NAME`, the configuration named after this
computer (`$env:COMPUTERNAME`, in lowercase) is used, or the only one there is.

```powershell
nix-windows switch -Flake C:\Users\me\dotfiles#laptop
nix-windows switch -Flake .#desktop -DryRun
nix-windows switch -Flake github:me/dotfiles#laptop      # fetched as it is now
nix-windows flake show -Flake C:\Users\me\dotfiles         # list windowsConfigurations
```

## Inputs and flake.lock

Inputs are written as in any flake:

```nix
inputs = {
  nix-windows.url = "github:wosahq/nix-windows";
  systems.url = "github:nix-systems/default";
  flake-utils = {
    url = "github:numtide/flake-utils";
    inputs.systems.follows = "systems";        # follows work, at any depth
  };
  wallpapers = {
    url = "github:me/wallpapers";
    flake = false;                             # plain source, no flake.nix
  };
  local-stuff.url = "path:./modules";          # relative to the flake
};
```

| Command | What it does |
| --- | --- |
| `nix-windows flake lock` | Lock inputs `flake.lock` doesn't have yet, and keep the rest |
| `nix-windows flake update` | Lock every input again at its newest revision |
| `nix-windows flake update NAME` | Lock only `NAME` (and its own inputs) again |

`switch` and `build` lock missing inputs on their own, as Nix does. Supported
input types: `github:`, `gitlab:`, `sourcehut:` (with a rev), `git+https:`
and other `git+` URLs (needs git), `path:` and tarball URLs.
`nixpkgs` and `flake-utils` work as bare registry names; anything else
needs a URL.

The lock file has the same format as upstream Nix's. A lock written by
upstream Nix works here too, and its `narHash` pins are checked.
nix-windows' own locks pin revisions but have no `narHash`.

On GitHub, locking asks the API for the current commit. Set `GITHUB_TOKEN`
if you hit its rate limit.

## Using inputs in modules

Pass `inputs` through `specialArgs`, as above, and modules can use them:

```nix
{ inputs, ... }:
{
  display.wallpaper.image = "${inputs.wallpapers}/mountains.jpg";
  imports = [ inputs.local-stuff.windowsModules.default ];
}
```

Every input has `outPath`, `rev`/`shortRev` (when locked to one),
`sourceInfo`, `inputs` and its `outputs`.

## Override an input

Try a local checkout without touching `flake.lock`:

```powershell
nix-windows switch -OverrideInput nix-windows=C:\src\nix-windows
nix-windows build -OverrideInput "a=C:\src\a,b=C:\src\b"
```

## What nix-windows' own flake exports

| Output | What it is |
| --- | --- |
| `lib.windowsSystem { modules; specialArgs; }` | Evaluate a configuration: `config`, `options`, `plan`, `planJSON`, `extendModules` |
| `lib.nwLib` | The `nwLib` helpers, outside a module |
| `lib.nixLib` | The vendored nixpkgs `lib` |
| `templates.default` | What `flake init` writes |
| `windowsConfigurations.example` | `examples/configuration.nix` |

`nix-windows.lib.windowsSystem` also evaluates under upstream Nix on Linux
or macOS. You can run `nix eval .#windowsConfigurations.my-pc.planJSON` to
check a configuration in CI, then apply it on Windows.
