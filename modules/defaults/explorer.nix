{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i notB;
  cfg = config.windows.defaults.explorer;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };

  advanced = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced";
  classicMenuKey = "HKCU\\Software\\Classes\\CLSID\\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}";
  ex = { restartExplorer = true; };
in
{
  options.windows.defaults.explorer = {
    showFileExtensions = opt types.bool "Show file name extensions.";
    showHiddenFiles = opt types.bool "Show hidden files and folders.";
    showProtectedOSFiles = opt types.bool "Show protected operating system files.";
    compactMode = opt types.bool "Use compact spacing between items.";
    openTo = opt (types.enum [ "thisPC" "home" "downloads" ]) "Where a new File Explorer window opens.";
    fullPathInTitle = opt types.bool "Show the full path in the title bar.";
    showRecentFiles = opt types.bool "Show recently used files in Home / Quick access.";
    showFrequentFolders = opt types.bool "Show frequently used folders in Quick access.";
    itemCheckBoxes = opt types.bool "Select items with check boxes.";
    classicContextMenu = opt types.bool ''
      Use the full Windows 10 style right-click menu instead of the Windows 11
      one. `false` removes the override.
    '';
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet cfg.showFileExtensions advanced "HideFileExt" notB ex)
    (regSet cfg.showHiddenFiles advanced "Hidden" (b: if b then 1 else 2) ex)
    (regSet cfg.showProtectedOSFiles advanced "ShowSuperHidden" b2i ex)
    (regSet cfg.compactMode advanced "UseCompactMode" b2i ex)
    (regSet cfg.openTo advanced "LaunchTo" (v: { thisPC = 1; home = 2; downloads = 3; }.${v}) ex)
    (regSet cfg.fullPathInTitle "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\CabinetState" "FullPath" b2i ex)
    (regSet cfg.showRecentFiles "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer" "ShowRecent" b2i ex)
    (regSet cfg.showFrequentFolders "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer" "ShowFrequent" b2i ex)
    (regSet cfg.itemCheckBoxes advanced "AutoCheckSelect" b2i ex)
    # The override works by the key existing with an empty default value.
    (regSet (if cfg.classicContextMenu == true then true else null) "${classicMenuKey}\\InprocServer32" "" (_: "") ex)
    (regSet (if cfg.classicContextMenu == false then false else null) classicMenuKey "" (_: nwLib.reg.deleteKey) ex)
  ];
}
