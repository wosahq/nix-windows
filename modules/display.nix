# Screens: wallpaper, scaling, text size, per-monitor modes, screen saver and
# lock screen.
{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i b2s;
  cfg = config.display;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };

  desktop = "HKCU\\Control Panel\\Desktop";
  cdm = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager";
  csp = "HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\PersonalizationCSP";

  imageType = types.either nwLib.types.path types.str;

  extOf =
    p:
    let
      m = builtins.match ".*(\\.[A-Za-z0-9]+)" (baseNameOf (toString p));
    in
    if m == null then ".jpg" else lib.toLower (builtins.head m);

  # A Nix path is copied next to nix-windows' state (so the configuration can
  # carry its own pictures); a string is used where it is.
  placeImage =
    name: image:
    if builtins.isPath image then
      {
        target = "%LOCALAPPDATA%\\nix-windows\\${name}${extOf image}";
        source = image;
      }
    else
      { target = nwLib.winPath image; source = null; };

  wp = cfg.wallpaper;
  wpImage = if wp.image == null then null else placeImage "wallpaper" wp.image;

  ls = cfg.lockScreen;
  lsImage = if ls.image == null then null else placeImage "lockscreen" ls.image;
  # the lock-screen policy is read by SYSTEM, so it needs a full path
  lsFullPath =
    if lsImage == null then null
    else lib.replaceStrings [ "%LOCALAPPDATA%" ] [ "${config.windows.user.home}\\AppData\\Local" ] lsImage.target;

  styles = {
    fill = { style = "10"; tile = "0"; };
    fit = { style = "6"; tile = "0"; };
    stretch = { style = "2"; tile = "0"; };
    tile = { style = "0"; tile = "1"; };
    center = { style = "0"; tile = "0"; };
    span = { style = "22"; tile = "0"; };
  };

  wpEvent = { notify = "wallpaper"; };
  so = { notify = "signOut"; };

  monitorType = types.submodule {
    options = {
      resolution = opt (types.strMatching "[0-9]+x[0-9]+") ''
        Resolution as `"WIDTHxHEIGHT"` in landscape terms, e.g. `"2560x1440"`;
        it's swapped for the portrait orientations.
      '';
      refreshRate = opt types.ints.positive "Refresh rate in Hz, e.g. `144`.";
      orientation = opt (types.enum [ "landscape" "portrait" "landscapeFlipped" "portraitFlipped" ]) "Rotation.";
      position = opt (types.submodule {
        options = {
          x = mkOption { type = types.int; description = "Left edge, in desktop pixels."; };
          y = mkOption { type = types.int; description = "Top edge, in desktop pixels."; };
        };
      }) "Where the monitor sits in the desktop (the primary monitor is at 0,0).";
    };
  };

  parseRes =
    r:
    if r == null then { width = null; height = null; }
    else
      let
        parts = lib.splitString "x" r;
      in
      { width = lib.toInt (builtins.elemAt parts 0); height = lib.toInt (builtins.elemAt parts 1); };
in
{
  options.display = {
    wallpaper = {
      image = opt imageType ''
        Desktop background picture. A Nix path (`./wallpaper.jpg`) is copied
        into nix-windows' state folder; a string is used as a Windows path.
      '';
      style = opt (types.enum [ "fill" "fit" "stretch" "tile" "center" "span" ]) "How the picture fits the screen.";
      color = opt (types.strMatching "#[0-9a-fA-F]{6}") ''
        Background colour (`"#RRGGBB"`), shown around a picture that doesn't
        fill the screen, or alone when there is no `image`.
      '';
    };

    scaling = opt (types.enum [ 100 125 150 175 200 225 250 300 350 ]) ''
      Display scaling in percent, for all monitors (the classic system-wide
      DPI setting). Takes effect after signing out. Per-monitor scaling isn't
      settable from the registry yet.
    '';

    textSize = opt (types.ints.between 100 225) "Text size in percent (Settings > Accessibility > Text size).";

    monitors = mkOption {
      type = types.attrsOf monitorType;
      default = { };
      example = lib.literalExpression ''
        {
          primary = { resolution = "2560x1440"; refreshRate = 165; };
          "2" = { orientation = "portrait"; position = { x = 2560; y = -400; }; };
        }
      '';
      description = ''
        Display modes per monitor. Name a monitor `primary`, by its number
        (`"1"`, `"2"`; the number Settings > Display shows), or by its device
        name (`"\\\\.\\DISPLAY1"`). Run `nix-windows displays` to list monitors and
        the modes they support. A monitor that leaves this set goes back to
        the mode it had before.
      '';
    };

    screenSaver = {
      enable = opt types.bool "Use a screen saver.";
      timeout = opt types.ints.positive "Minutes of inactivity before it starts.";
      lockOnResume = opt types.bool "Show the sign-in screen when it ends.";
      program = opt types.str ''
        The .scr to run, e.g. `"C:\\Windows\\System32\\Mystify.scr"`. Default
        when enabled and unset: the blank screen saver.
      '';
    };

    lockScreen = {
      image = opt imageType ''
        Lock-screen picture (uses the PersonalizationCSP policy, so it needs
        elevation). A Nix path is copied as for the wallpaper.
      '';
      spotlight = opt types.bool "Windows Spotlight pictures on the lock screen.";
      tips = opt types.bool "Fun facts, tips and tricks on the lock screen.";
    };
  };

  config = {
    # optionalAttrs, not mkIf: the attribute names must not be computed when
    # there is no image
    windows.files = lib.mkMerge [
      (lib.optionalAttrs (wpImage != null && wpImage.source != null) { ${wpImage.target}.source = wpImage.source; })
      (lib.optionalAttrs (lsImage != null && lsImage.source != null) { ${lsImage.target}.source = lsImage.source; })
    ];

    windows.registryEntries = lib.concatLists [
      (regSet wp.style desktop "WallpaperStyle" (s: styles.${s}.style) wpEvent)
      (regSet wp.style desktop "TileWallpaper" (s: styles.${s}.tile) wpEvent)
      (regSet wp.color "HKCU\\Control Panel\\Colors" "Background" nwLib.colorRGBString wpEvent)

      (regSet cfg.scaling desktop "LogPixels" (s: s * 96 / 100) so)
      (regSet cfg.scaling desktop "Win8DpiScaling" (_: 1) so)
      (regSet cfg.textSize "HKCU\\Software\\Microsoft\\Accessibility" "TextScaleFactor" (n: n) so)

      (regSet cfg.screenSaver.enable desktop "ScreenSaveActive" b2s { })
      (regSet cfg.screenSaver.timeout desktop "ScreenSaveTimeOut" (m: toString (m * 60)) { })
      (regSet cfg.screenSaver.lockOnResume desktop "ScreenSaverIsSecure" b2s { })
      (regSet
        (if cfg.screenSaver.program != null then cfg.screenSaver.program
         else if cfg.screenSaver.enable == true then "C:\\Windows\\System32\\scrnsave.scr" else null)
        desktop "SCRNSAVE.EXE" (p: p) { })

      (regSet lsFullPath csp "LockScreenImagePath" (p: p) { })
      (regSet lsFullPath csp "LockScreenImageUrl" (p: p) { })
      (regSet lsFullPath csp "LockScreenImageStatus" (_: 1) { })
      (regSet ls.spotlight cdm "RotatingLockScreenEnabled" b2i { })
      (regSet ls.tips cdm "RotatingLockScreenOverlayEnabled" b2i { })
      (regSet ls.tips cdm "SubscribedContent-338387Enabled" b2i { })
    ];

    system.plan.display = {
      wallpaper =
        if wp.image == null && wp.color == null then null
        else { image = if wpImage == null then "" else wpImage.target; };
      monitors = lib.mapAttrsToList (
        name: m:
        parseRes m.resolution
        // {
          inherit name;
          inherit (m) refreshRate orientation;
          x = if m.position == null then null else m.position.x;
          y = if m.position == null then null else m.position.y;
        }
      ) cfg.monitors;
    };
  };
}
