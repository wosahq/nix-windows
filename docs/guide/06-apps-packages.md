---
title: Apps and Nix packages
group: Software
summary: winget apps, packages built by nova-nix into C:\nix\store, nix.conf.
---

# Apps and Nix packages

There are two ways to get software:

- **winget** for the apps you know: browsers, editors, runtimes, Store apps.
- **nova-nix** for packages built from Nix expressions into `C:\nix\store`,
  either from nova-pkgs (the native Windows package set) or your own.

## winget

```nix
windows.winget = {
  packages = [
    "Git.Git"
    "Microsoft.PowerShell"
    "Microsoft.VisualStudioCode"
    { id = "Python.Python.3.13"; scope = "user"; }
    { id = "9NBLGGH4NNS1"; source = "msstore"; }       # a Microsoft Store app
    { id = "Mozilla.Firefox"; version = "133.0"; }     # pinned
  ];
  cleanup = "uninstall";   # remove apps you take off the list
  upgrade = false;         # true: upgrade unpinned apps on every switch
};
```

`cleanup = "uninstall"` only ever removes apps that nix-windows installed
itself. An app that was already there when you added it to the list is left
alone when you take it off.

## Nix packages

```nix
nix.packages = [
  "hello"                                        # <nova-pkgs>.hello
  { attr = "mytool"; file = ./pkgs/default.nix; } # your own expression
];
```

Each package is built (or downloaded from nova-nix's binary cache), rooted
against garbage collection under `%LOCALAPPDATA%\nix-windows\gcroots`, and its
`bin` folder goes on your PATH.

> nova-pkgs is young: it has GNU Hello, a Rust toolchain and the bootstrap
> compilers, built from source starting at a hex seed. Expect the set to grow;
> until then, use winget for everyday apps.

## nix.conf

```nix
nix.settings = {
  max-jobs = 4;
  substituters = [ "https://cache.novavero.ai" ];
};
```

This writes `%APPDATA%\nix\nix.conf` as UTF-8 without a byte-order mark,
which nova-nix requires.

## Cleaning up

```powershell
nix-windows gc    # delete old generations, then nova-nix store gc
```
