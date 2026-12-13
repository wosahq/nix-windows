---
title: Windows, Explorer and input
group: Your desktop
summary: Snap layouts, Alt+Tab, virtual desktops, animations, File Explorer, keyboard and mouse, privacy.
---

# Windows, Explorer and input

## Snap and multitasking

```nix
windows.defaults.windowManagement = {
  snap = true;
  snapAssist = false;              # don't suggest what to snap next
  snapLayoutsOnMaximize = true;    # hover the maximise button
  snapBar = false;                 # drag-to-top layouts
  shakeToMinimize = false;
  altTabTabs = "none";             # none, three, five, twenty browser tabs
};

windows.defaults.virtualDesktops = {
  taskbarShowsAllDesktops = false;
  altTabShowsAllDesktops = false;
};
```

## Animations and effects

```nix
windows.defaults.effects = {
  animations = false;       # window and taskbar animations
  dragFullWindows = true;
  fontSmoothing = true;     # ClearType
};
```

These take effect after you sign out.

## File Explorer

```nix
windows.defaults.explorer = {
  showFileExtensions = true;
  showHiddenFiles = true;
  showProtectedOSFiles = false;
  compactMode = true;
  openTo = "thisPC";          # thisPC, home, downloads
  fullPathInTitle = true;
  showRecentFiles = false;
  showFrequentFolders = false;
  itemCheckBoxes = false;
  classicContextMenu = true;  # the full right-click menu
};
```

## Keyboard and mouse

```nix
windows.defaults.input = {
  keyboardDelay = 0;          # 0 (shortest) to 3
  keyboardSpeed = 31;         # 0 to 31 (fastest)
  mouseAcceleration = false;  # "Enhance pointer precision"
  mouseSpeed = 10;            # 1 to 20
  scrollLines = 3;
  cursorSize = 2;             # 1 to 15; applies straight away
  stickyKeysShortcut = false; # no Sticky Keys from pressing Shift 5 times
};
```

## Privacy

```nix
windows.defaults.privacy = {
  advertisingId = false;
  webSearchInStart = false;    # no Bing results in Start (user policy, elevates once)
  tailoredExperiences = false;
  suggestedContent = false;
  tipsAndTricks = false;
};
```
