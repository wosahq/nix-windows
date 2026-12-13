---
title: Taskbar and dock
group: Your desktop
summary: Pinned apps, auto-hide, alignment, multi-monitor taskbars, clock, Start menu.
---

# Taskbar and dock

On Windows the taskbar is the dock. nix-windows can manage what's pinned on
it, how it behaves and what it shows.

## Pinned apps

```nix
windows.defaults.taskbar.pins = [
  "Microsoft.Windows.Explorer"                       # File Explorer
  "MSEdge"                                           # Edge
  "Microsoft.WindowsTerminal_8wekyb3d8bbwe!App"      # Terminal (a Store app)
  "%APPDATA%\\Microsoft\\Windows\\Start Menu\\Programs\\Visual Studio Code\\Visual Studio Code.lnk"
];
windows.defaults.taskbar.replacePins = true;         # drop Windows' default pins
```

Each entry is one of three kinds, told apart by its shape:

| Looks like | Kind | Example |
| --- | --- | --- |
| contains `!` | AppUserModelID of a Store app | `Microsoft.WindowsCalculator_8wekyb3d8bbwe!App` |
| ends in `.lnk` | Path to a Start-menu shortcut | `%APPDATA%\...\Programs\Obsidian.lnk` |
| anything else | DesktopApplicationID | `MSEdge`, `Microsoft.Windows.Explorer` |

To find an app's ID, run:

```powershell
Get-StartApps | Sort-Object Name
```

This uses Windows' own taskbar layout policy: nix-windows writes a
LayoutModification XML file and points the `StartLayoutFile` policy at it,
which needs elevation once. Windows applies the pins when Explorer starts and
the file has changed; nix-windows restarts Explorer for you.

## Behaviour

```nix
windows.defaults.taskbar = {
  alignment = "left";            # or "center"
  autoHide = true;
  search = "icon";               # hidden, icon, box, iconAndLabel
  taskView = false;
  widgets = false;               # machine policy, needs elevation
  copilot = false;
  combineButtons = "never";      # always, whenFull, never
  badges = true;
  flashing = true;
  endTask = true;                # "End task" in the right-click menu
  clockSeconds = true;
};
```

`autoHide` is stored in a binary value (`StuckRects3`), along with the
taskbar's position and size. nix-windows changes only the auto-hide flag in
that value, using `nwLib.reg.patchBytes`, and leaves the rest alone.

## Several monitors

```nix
windows.defaults.taskbar = {
  showOnAllDisplays = true;
  multiDisplayButtons = "whereOpen";       # allTaskbars, mainAndWhereOpen, whereOpen
  combineButtonsOtherDisplays = "whenFull";
};
```

## Start menu

```nix
windows.defaults.start = {
  layout = "morePins";               # default, morePins, moreRecommendations
  showRecommendations = false;
  showRecentItems = false;
  showMostUsed = false;
  showAccountNotifications = false;
};
```

## A third-party dock

If you'd rather have a macOS-style dock, install one with winget (search with
`winget search dock`) and let it have the screen edge:

```nix
windows.winget.packages = [ "<the dock's winget id>" ];
windows.defaults.taskbar.autoHide = true;
```