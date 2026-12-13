{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i;
  cfg = config.windows.defaults.input;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };
  mouse = "HKCU\\Control Panel\\Mouse";
  so = { notify = "signOut"; };
  cur = { notify = "cursor"; };
in
{
  options.windows.defaults.input = {
    mouseAcceleration = opt types.bool "Enhance pointer precision (mouse acceleration). Takes effect after signing out.";
    mouseSpeed = opt (types.ints.between 1 20) "Pointer speed, 1-20 (Windows' default is 10). Takes effect after signing out.";
    swapMouseButtons = opt types.bool "Swap the primary and secondary mouse buttons. Takes effect after signing out.";
    scrollLines = opt (types.ints.between 1 100) "Lines to scroll per mouse-wheel notch.";
    keyboardDelay = opt (types.ints.between 0 3) "Keyboard repeat delay, 0 (shortest) to 3. Takes effect after signing out.";
    keyboardSpeed = opt (types.ints.between 0 31) "Keyboard repeat rate, 0 to 31 (fastest). Takes effect after signing out.";
    cursorSize = opt (types.ints.between 1 15) "Mouse pointer size, 1 (normal) to 15, as in Settings > Accessibility.";
    stickyKeysShortcut = opt types.bool "Turn Sticky Keys on by pressing Shift five times.";
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet cfg.mouseAcceleration mouse "MouseSpeed" (b: if b then "1" else "0") so)
    (regSet cfg.mouseAcceleration mouse "MouseThreshold1" (b: if b then "6" else "0") so)
    (regSet cfg.mouseAcceleration mouse "MouseThreshold2" (b: if b then "10" else "0") so)
    (regSet cfg.mouseSpeed mouse "MouseSensitivity" toString so)
    (regSet cfg.swapMouseButtons mouse "SwapMouseButtons" (b: if b then "1" else "0") so)
    (regSet cfg.scrollLines "HKCU\\Control Panel\\Desktop" "WheelScrollLines" toString so)
    (regSet cfg.keyboardDelay "HKCU\\Control Panel\\Keyboard" "KeyboardDelay" toString so)
    (regSet cfg.keyboardSpeed "HKCU\\Control Panel\\Keyboard" "KeyboardSpeed" toString so)
    (regSet cfg.cursorSize "HKCU\\Software\\Microsoft\\Accessibility" "CursorSize" (n: n) cur)
    (regSet cfg.cursorSize "HKCU\\Control Panel\\Cursors" "CursorBaseSize" (n: 32 + (n - 1) * 16) cur)
    # 510 is Windows' default Flags value; 506 turns the shortcut off
    (regSet cfg.stickyKeysShortcut "HKCU\\Control Panel\\Accessibility\\StickyKeys" "Flags" (b: if b then "510" else "506") so)
  ];
}
