{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i b2s;
  cfg = config.windows.defaults.theme;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };

  personalize = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
  dwm = "HKCU\\Software\\Microsoft\\Windows\\DWM";
  accentKey = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Accent";
  ex = { restartExplorer = true; };

  light = v: if v == "light" then 1 else 0;
  appsMode = if cfg.appMode != null then cfg.appMode else cfg.mode;
  sysMode = if cfg.systemMode != null then cfg.systemMode else cfg.mode;

  accent = cfg.accentColor;
  fixedAccent = if accent == null || accent == "auto" then null else accent;
in
{
  options.windows.defaults.theme = {
    mode = opt (types.enum [ "light" "dark" ]) "Light or dark mode, for both apps and Windows itself.";
    appMode = opt (types.enum [ "light" "dark" ]) "Light or dark mode for apps only (overrides `mode`).";
    systemMode = opt (types.enum [ "light" "dark" ]) "Light or dark mode for Windows (taskbar, Start) only (overrides `mode`).";
    transparency = opt types.bool "Transparency effects (Mica, acrylic).";
    accentColor = opt (types.either (types.enum [ "auto" ]) (types.strMatching "#[0-9a-fA-F]{6}")) ''
      Accent colour as `"#RRGGBB"`, or `"auto"` to take it from the wallpaper.
    '';
    accentOnTitleBars = opt types.bool "Show the accent colour on title bars and window borders.";
    accentOnStartAndTaskbar = opt types.bool "Show the accent colour on Start and the taskbar (dark mode only).";
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet appsMode personalize "AppsUseLightTheme" light { })
    (regSet sysMode personalize "SystemUsesLightTheme" light ex)
    (regSet cfg.transparency personalize "EnableTransparency" b2i { })
    (regSet cfg.accentOnTitleBars dwm "ColorPrevalence" b2i { })
    (regSet cfg.accentOnStartAndTaskbar personalize "ColorPrevalence" b2i ex)

    (regSet accent "HKCU\\Control Panel\\Desktop" "AutoColorization" (v: b2s (v == "auto")) ex)
    (regSet fixedAccent dwm "AccentColor" nwLib.colorABGR ex)
    (regSet fixedAccent dwm "ColorizationColor" (nwLib.colorARGB 196) ex)
    (regSet fixedAccent dwm "ColorizationAfterglow" (nwLib.colorARGB 196) ex)
    (regSet fixedAccent accentKey "AccentColorMenu" nwLib.colorABGR ex)
    (regSet fixedAccent accentKey "StartColorMenu" nwLib.colorABGR ex)
  ];
}
