{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i notB;
  cfg = config.windows.defaults.privacy;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };
  cdm = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager";
in
{
  options.windows.defaults.privacy = {
    advertisingId = opt types.bool "Let apps use the advertising ID.";
    webSearchInStart = opt types.bool ''
      Show Bing web results in Start and Search. Uses a user policy, so it
      needs elevation once.
    '';
    tailoredExperiences = opt types.bool "Tailored experiences from diagnostic data.";
    suggestedContent = opt types.bool "Suggested content and app suggestions in Settings and Start.";
    tipsAndTricks = opt types.bool "Tips, tricks and suggestions as you use Windows.";
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet cfg.advertisingId "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\AdvertisingInfo" "Enabled" b2i { })
    (regSet cfg.webSearchInStart "HKCU\\Software\\Policies\\Microsoft\\Windows\\Explorer" "DisableSearchBoxSuggestions" notB { restartExplorer = true; })
    (regSet cfg.tailoredExperiences "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Privacy" "TailoredExperiencesWithDiagnosticDataEnabled" b2i { })
    (regSet cfg.suggestedContent cdm "SubscribedContent-338393Enabled" b2i { })
    (regSet cfg.suggestedContent cdm "SubscribedContent-353694Enabled" b2i { })
    (regSet cfg.suggestedContent cdm "SystemPaneSuggestionsEnabled" b2i { })
    (regSet cfg.tipsAndTricks cdm "SubscribedContent-338389Enabled" b2i { })
  ];
}
