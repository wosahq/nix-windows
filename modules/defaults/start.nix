{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i;
  cfg = config.windows.defaults.start;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };
  advanced = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced";
  ex = { restartExplorer = true; };
in
{
  options.windows.defaults.start = {
    layout = opt (types.enum [ "default" "morePins" "moreRecommendations" ]) "How Start splits its space between pins and recommendations.";
    showMostUsed = opt types.bool "Show most used apps (tracks app launches).";
    showRecentItems = opt types.bool "Show recently opened items in Start, Jump Lists and File Explorer.";
    showRecommendations = opt types.bool "Show recommendations for tips, shortcuts and new apps.";
    showAccountNotifications = opt types.bool "Show account-related notifications in Start.";
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet cfg.layout advanced "Start_Layout" (v: { default = 0; morePins = 1; moreRecommendations = 2; }.${v}) ex)
    (regSet cfg.showMostUsed advanced "Start_TrackProgs" b2i ex)
    (regSet cfg.showRecentItems advanced "Start_TrackDocs" b2i ex)
    (regSet cfg.showRecommendations advanced "Start_IrisRecommendations" b2i ex)
    (regSet cfg.showAccountNotifications advanced "Start_AccountNotifications" b2i ex)
  ];
}
