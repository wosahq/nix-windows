# Power: plan, screen-off and sleep timers, lid and power button, brightness.
# Applied with powercfg to the active power plan; a setting that leaves the
# configuration gets back the value it had before.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.power;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };

  # an { ac; dc; } pair: plugged in / on battery
  pair = type: what: {
    ac = opt type "${what} when plugged in.";
    dc = opt type "${what} on battery.";
  };

  actions = { nothing = 0; sleep = 1; hibernate = 2; shutdown = 3; turnOffDisplay = 4; };
  actionType = types.enum (builtins.attrNames actions);

  plans = {
    balanced = "381b4222-f694-41f0-9685-ff5bb260df2e";
    highPerformance = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c";
    powerSaver = "a1841308-3541-4fab-bc81-f71556f20b4a";
    ultimatePerformance = "e9a42b02-d5df-448d-aa00-03f14749eb61";
  };

  setting =
    label: subgroup: name: f: p:
    lib.optional (p.ac != null || p.dc != null) {
      inherit label subgroup;
      setting = name;
      ac = if p.ac == null then null else f p.ac;
      dc = if p.dc == null then null else f p.dc;
    };

  minutes = m: m * 60;
  b2i = b: if b then 1 else 0;
in
{
  options.power = {
    plan = opt (types.either (types.enum (builtins.attrNames plans)) (types.strMatching "[0-9a-fA-F-]{36}")) ''
      The active power plan: `balanced`, `highPerformance`, `powerSaver`,
      `ultimatePerformance` (created on first use), or a plan GUID from
      `powercfg /list`.
    '';
    screenOff = pair types.ints.unsigned "Minutes before the screen turns off (0 = never)";
    sleep = pair types.ints.unsigned "Minutes before the PC sleeps (0 = never)";
    hibernateAfter = pair types.ints.unsigned "Minutes before the PC hibernates (0 = never)";
    diskOff = pair types.ints.unsigned "Minutes before hard disks turn off (0 = never)";
    lidAction = pair actionType "What closing the lid does";
    powerButtonAction = pair actionType "What the power button does";
    sleepButtonAction = pair actionType "What the sleep button does";
    brightness = pair (types.ints.between 0 100) "Display brightness in percent";
    adaptiveBrightness = pair types.bool "Adapt brightness to ambient light";
    hibernate = opt types.bool "Make hibernation available (`powercfg /hibernate`). Needs elevation.";

    settings = mkOption {
      type = types.listOf (types.submodule {
        options = {
          subgroup = mkOption { type = types.str; description = "Subgroup GUID or alias, e.g. `SUB_VIDEO`."; };
          setting = mkOption { type = types.str; description = "Setting GUID or alias, e.g. `VIDEOIDLE`."; };
          ac = mkOption { type = types.nullOr types.int; default = null; description = "Value when plugged in."; };
          dc = mkOption { type = types.nullOr types.int; default = null; description = "Value on battery."; };
        };
      });
      default = [ ];
      example = [ { subgroup = "SUB_PROCESSOR"; setting = "PROCTHROTTLEMAX"; ac = 100; dc = 80; } ];
      description = "Any other powercfg setting of the active plan (`powercfg /query` lists them).";
    };
  };

  config.system.plan.power = {
    plan = if cfg.plan == null then null else plans.${cfg.plan} or cfg.plan;
    inherit (cfg) hibernate;
    settings = lib.concatLists [
      (setting "screen off" "SUB_VIDEO" "VIDEOIDLE" minutes cfg.screenOff)
      (setting "sleep" "SUB_SLEEP" "STANDBYIDLE" minutes cfg.sleep)
      (setting "hibernate after" "SUB_SLEEP" "HIBERNATEIDLE" minutes cfg.hibernateAfter)
      (setting "disk off" "SUB_DISK" "DISKIDLE" minutes cfg.diskOff)
      (setting "lid action" "SUB_BUTTONS" "LIDACTION" (a: actions.${a}) cfg.lidAction)
      (setting "power button" "SUB_BUTTONS" "PBUTTONACTION" (a: actions.${a}) cfg.powerButtonAction)
      (setting "sleep button" "SUB_BUTTONS" "SBUTTONACTION" (a: actions.${a}) cfg.sleepButtonAction)
      (setting "brightness" "SUB_VIDEO" "aded5e82-b909-4619-9949-f5d71dac0bcb" (n: n) cfg.brightness)
      (setting "adaptive brightness" "SUB_VIDEO" "ADAPTBRIGHT" b2i cfg.adaptiveBrightness)
      (map (s: s // { label = "${s.subgroup}/${s.setting}"; }) cfg.settings)
    ];
  };
}
