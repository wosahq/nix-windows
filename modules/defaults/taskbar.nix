# The taskbar: Windows' dock.
{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i notB;
  cfg = config.windows.defaults.taskbar;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };

  advanced = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced";
  ex = { restartExplorer = true; };

  glom = v: { always = 0; whenFull = 1; never = 2; }.${v};

  # --- pinned apps -----------------------------------------------------------
  pinType = types.submodule {
    options = {
      aumid = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "AppUserModelID of a Store/packaged app, e.g. `Microsoft.WindowsTerminal_8wekyb3d8bbwe!App`.";
      };
      id = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "DesktopApplicationID of a desktop app, e.g. `MSEdge` or `Microsoft.Windows.Explorer`.";
      };
      link = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Path to a .lnk shortcut, usually under `%APPDATA%\\Microsoft\\Windows\\Start Menu\\Programs`.";
      };
    };
  };

  # Strings are sorted by shape: with `!` an AUMID, ending in .lnk a
  # shortcut, otherwise a DesktopApplicationID.
  toPin =
    p:
    if builtins.isString p then
      (
        if lib.hasInfix "!" p then { aumid = p; id = null; link = null; }
        else if lib.hasSuffix ".lnk" (lib.toLower p) then { aumid = null; id = null; link = p; }
        else { aumid = null; id = p; link = null; }
      )
    else
      p;

  pinXml =
    p:
    let
      e = nwLib.xmlEscape;
    in
    if p.aumid != null then
      ''<taskbar:UWA AppUserModelID="${e p.aumid}" />''
    else if p.link != null then
      ''<taskbar:DesktopApp DesktopApplicationLinkPath="${e p.link}" />''
    else
      ''<taskbar:DesktopApp DesktopApplicationID="${e p.id}" />'';

  layoutPath = "%LOCALAPPDATA%\\nix-windows\\taskbar-layout.xml";

  layoutXml = ''
    <?xml version="1.0" encoding="utf-8"?>
    <!-- Written by nix-windows from windows.defaults.taskbar.pins -->
    <LayoutModificationTemplate
        xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification"
        xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout"
        xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout"
        xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout"
        Version="1">
      <CustomTaskbarLayoutCollection${lib.optionalString cfg.replacePins " PinListPlacement=\"Replace\""}>
        <defaultlayout:TaskbarLayout>
          <taskbar:TaskbarPinList>
    ${lib.concatMapStringsSep "\n" (p: "          " + pinXml (toPin p)) cfg.pins}
          </taskbar:TaskbarPinList>
        </defaultlayout:TaskbarLayout>
      </CustomTaskbarLayoutCollection>
    </LayoutModificationTemplate>
  '';

  policyKey = "HKCU\\Software\\Policies\\Microsoft\\Windows\\Explorer";
in
{
  options.windows.defaults.taskbar = {
    alignment = opt (types.enum [ "left" "center" ]) "Where taskbar icons sit.";
    autoHide = opt types.bool ''
      Hide the taskbar automatically. This sets the flag inside the
      `StuckRects3` binary value and leaves the rest of that value alone.
    '';
    search = opt (types.enum [ "hidden" "icon" "box" "iconAndLabel" ]) "How search appears on the taskbar.";
    taskView = opt types.bool "Show the Task View button.";
    widgets = opt types.bool ''
      Show Widgets. Uses the machine policy `AllowNewsAndInterests`, the one
      setting Windows doesn't block, so it needs elevation. `true` removes the policy.
    '';
    copilot = opt types.bool "Show the Copilot button.";
    combineButtons = opt (types.enum [ "always" "whenFull" "never" ]) "Combine taskbar buttons and hide labels, on the main taskbar.";
    combineButtonsOtherDisplays = opt (types.enum [ "always" "whenFull" "never" ]) "Combine taskbar buttons on the taskbars of other displays.";
    showOnAllDisplays = opt types.bool "Show the taskbar on every display.";
    multiDisplayButtons = opt (types.enum [ "allTaskbars" "mainAndWhereOpen" "whereOpen" ]) ''
      With several displays, which taskbar shows a window's button.
    '';
    badges = opt types.bool "Show badges (unread counters) on taskbar apps.";
    flashing = opt types.bool "Let apps flash their taskbar button.";
    endTask = opt types.bool "Add *End task* to taskbar buttons' right-click menu.";
    clockSeconds = opt types.bool "Show seconds in the system-tray clock.";

    pins = mkOption {
      type = types.nullOr (types.listOf (types.either types.str pinType));
      default = null;
      example = [
        "Microsoft.Windows.Explorer"
        "MSEdge"
        "Microsoft.WindowsTerminal_8wekyb3d8bbwe!App"
        "%APPDATA%\\Microsoft\\Windows\\Start Menu\\Programs\\Visual Studio Code\\Visual Studio Code.lnk"
      ];
      description = ''
        Apps pinned to the taskbar, in order. Each one is an AppUserModelID
        (contains `!`), a .lnk shortcut path, or a DesktopApplicationID
        (`Get-StartApps` lists the IDs of everything installed).

        Uses Windows' own taskbar layout policy (a LayoutModification XML
        file plus the `StartLayoutFile` policy), so it needs elevation once.
        Windows applies the layout when Explorer starts and the file has
        changed. `null` leaves the pins alone.
      '';
    };
    replacePins = mkOption {
      type = types.bool;
      default = true;
      description = "Replace Windows' default pins (Edge, Store, ...) with `pins` instead of adding to them.";
    };
  };

  config = {
    windows.registryEntries = lib.concatLists [
      (regSet cfg.alignment advanced "TaskbarAl" (v: if v == "left" then 0 else 1) ex)
      (regSet cfg.autoHide "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StuckRects3" "Settings"
        (b: nwLib.reg.patchBytes 8 [ (if b then 3 else 2) ]) ex)
      (regSet cfg.search "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Search" "SearchboxTaskbarMode"
        (v: { hidden = 0; icon = 1; box = 2; iconAndLabel = 3; }.${v}) ex)
      (regSet cfg.taskView advanced "ShowTaskViewButton" b2i ex)
      (regSet cfg.widgets "HKLM\\SOFTWARE\\Policies\\Microsoft\\Dsh" "AllowNewsAndInterests"
        (b: if b then nwLib.reg.delete else 0) ex)
      (regSet cfg.copilot advanced "ShowCopilotButton" b2i ex)
      (regSet cfg.combineButtons advanced "TaskbarGlomLevel" glom ex)
      (regSet cfg.combineButtonsOtherDisplays advanced "MMTaskbarGlomLevel" glom ex)
      (regSet cfg.showOnAllDisplays advanced "MMTaskbarEnabled" b2i ex)
      (regSet cfg.multiDisplayButtons advanced "MMTaskbarMode"
        (v: { allTaskbars = 0; mainAndWhereOpen = 1; whereOpen = 2; }.${v}) ex)
      (regSet cfg.badges advanced "TaskbarBadges" b2i ex)
      (regSet cfg.flashing advanced "TaskbarFlashing" b2i ex)
      (regSet cfg.endTask "${advanced}\\TaskbarDeveloperSettings" "TaskbarEndTask" b2i ex)
      (regSet cfg.clockSeconds advanced "ShowSecondsInSystemClock" b2i ex)
      (regSet cfg.pins policyKey "StartLayoutFile" (_: nwLib.reg.expandString layoutPath) ex)
      (regSet cfg.pins policyKey "LockedStartLayout" (_: 1) ex)
    ];

    windows.files = lib.mkIf (cfg.pins != null) {
      ${layoutPath}.text = layoutXml;
    };
  };
}
