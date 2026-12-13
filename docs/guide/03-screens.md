---
title: Screens and display
group: Your desktop
summary: Wallpaper, accent colour, scaling, resolution and refresh rate, rotation, screen saver, lock screen.
---

# Screens and display

## Wallpaper

```nix
display.wallpaper = {
  image = ./wallpapers/mountains.jpg;   # a Nix path is copied with the config
  style = "fill";                       # fill, fit, stretch, tile, center, span
  color = "#1b2838";                    # shown around a picture that doesn't fill
};
```

A Nix path such as `./wallpapers/mountains.jpg` is copied to
`%LOCALAPPDATA%\nix-windows\`, so the picture travels with your configuration.
A string such as `"C:\\Pictures\\x.jpg"` is used where it is. With only
`color` set, you get a solid-colour desktop. Remove the whole block and the
previous wallpaper comes back.

## Colours and dark mode

```nix
windows.defaults.theme = {
  mode = "dark";                # or appMode / systemMode separately
  accentColor = "#0078D4";      # or "auto" to follow the wallpaper
  accentOnTitleBars = true;
  accentOnStartAndTaskbar = false;
  transparency = true;
};
```

## Resolution, refresh rate, rotation, layout

First see what your monitors support:

```powershell
nix-windows displays
```

```text
1  \\.\DISPLAY1  [primary]  (Generic PnP Monitor)
   now:   1920x1080 @ 144 Hz, landscape, at 0,0
   modes:
     1920x1080   144, 120, 100, 75, 60, 48 Hz
     1680x1050   144, 120, 100, 75, 60, 48 Hz
```

Then declare the modes you want:

```nix
display.monitors = {
  primary = { resolution = "2560x1440"; refreshRate = 165; };
  "2" = {
    orientation = "portrait";
    position = { x = 2560; y = -400; };   # right of the primary, raised a bit
  };
};
```

Name a monitor `primary`, by its number (`"2"`), or by its device name
(`"\\\\.\\DISPLAY2"`). Give `resolution` in landscape terms; nix-windows swaps
it for portrait. A mode the monitor doesn't support is refused with an error
before anything changes, and a monitor you take out of the configuration goes
back to the mode it had.

## Scaling and text size

```nix
display.scaling = 125;    # percent, for all monitors; after signing out
display.textSize = 110;   # Settings > Accessibility > Text size
```

> Per-monitor scaling lives under monitor-specific registry IDs that change
> with the hardware, so `display.scaling` sets the system-wide value.

## Screen saver and lock screen

```nix
display.screenSaver = {
  enable = true;
  timeout = 10;                  # minutes
  lockOnResume = true;
  program = "C:\\Windows\\System32\\Mystify.scr";
};

display.lockScreen = {
  image = ./wallpapers/lock.jpg; # needs elevation (PersonalizationCSP)
  spotlight = false;
  tips = false;
};
```

## When the screen turns off

That's a power setting; see [Power](#guide-power):

```nix
power.screenOff = { ac = 15; dc = 5; };
power.brightness.dc = 60;
```

## What isn't possible (yet)

- **Night light** is stored in an undocumented binary blob that Windows
  rewrites on its own, so it can't be managed reliably.
- **HDR** has no supported switch outside the Settings app.
- **Per-monitor scaling**: see above.
