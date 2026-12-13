# Window management, multitasking and animations.
{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i notB b2s;
  cfg = config.windows.defaults;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };
  advanced = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced";
  desktop = "HKCU\\Control Panel\\Desktop";
  ex = { restartExplorer = true; };
  so = { notify = "signOut"; };
in
{
  options.windows.defaults = {
    windowManagement = {
      snap = opt types.bool "Snap windows to screen edges and corners.";
      snapAssist = opt types.bool "Suggest what to snap next to a snapped window.";
      snapLayoutsOnMaximize = opt types.bool "Show snap layouts when hovering over a window's maximise button.";
      snapBar = opt types.bool "Show snap layouts when dragging a window to the top of the screen.";
      shakeToMinimize = opt types.bool "Shake a title bar to minimise every other window.";
      altTabTabs = opt (types.enum [ "none" "three" "five" "twenty" ]) ''
        Browser tabs shown in Alt+Tab: `none` shows windows only.
      '';
    };

    virtualDesktops = {
      taskbarShowsAllDesktops = opt types.bool "The taskbar shows windows from every desktop, not only the current one.";
      altTabShowsAllDesktops = opt types.bool "Alt+Tab shows windows from every desktop, not only the current one.";
    };

    effects = {
      animations = opt types.bool "Animate windows when minimising and maximising, and the taskbar. Takes effect after signing out.";
      dragFullWindows = opt types.bool "Show window contents while dragging. Takes effect after signing out.";
      fontSmoothing = opt types.bool "Smooth edges of screen fonts (ClearType). Takes effect after signing out.";
    };
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet cfg.windowManagement.snap desktop "WindowArrangementActive" b2s so)
    (regSet cfg.windowManagement.snapAssist advanced "SnapAssist" b2i ex)
    (regSet cfg.windowManagement.snapLayoutsOnMaximize advanced "EnableSnapAssistFlyout" b2i ex)
    (regSet cfg.windowManagement.snapBar advanced "EnableSnapBar" b2i ex)
    (regSet cfg.windowManagement.shakeToMinimize advanced "DisallowShaking" notB ex)
    (regSet cfg.windowManagement.altTabTabs advanced "MultiTaskingAltTabFilter"
      (v: { twenty = 0; five = 1; three = 2; none = 3; }.${v}) ex)

    (regSet cfg.virtualDesktops.taskbarShowsAllDesktops advanced "VirtualDesktopTaskbarFilter" notB ex)
    (regSet cfg.virtualDesktops.altTabShowsAllDesktops advanced "VirtualDesktopAltTabFilter" notB ex)

    (regSet cfg.effects.animations "${desktop}\\WindowMetrics" "MinAnimate" b2s so)
    (regSet cfg.effects.animations advanced "TaskbarAnimations" b2i ex)
    (regSet cfg.effects.dragFullWindows desktop "DragFullWindows" b2s so)
    (regSet cfg.effects.fontSmoothing desktop "FontSmoothing" (b: if b then "2" else "0") so)
  ];
}
