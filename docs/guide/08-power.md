---
title: Power
group: System
summary: Power plans, screen-off and sleep timers, lid and buttons, brightness, hibernation.
---

# Power

```nix
power = {
  plan = "balanced";            # balanced, highPerformance, powerSaver,
                                # ultimatePerformance, or a GUID
  screenOff = { ac = 15; dc = 5; };    # minutes, 0 = never
  sleep     = { ac = 0;  dc = 15; };
  hibernateAfter.dc = 120;
  diskOff.ac = 20;

  lidAction = { ac = "nothing"; dc = "sleep"; };   # nothing, sleep, hibernate,
                                                  # shutdown, turnOffDisplay
  powerButtonAction.ac = "shutdown";

  brightness.dc = 60;           # percent
  adaptiveBrightness = { ac = false; dc = true; };

  hibernate = true;             # powercfg /hibernate on (elevated)
};
```

`ac` is plugged in, `dc` on battery. On a desktop PC only `ac` matters.

Settings go into the **active** power plan through `powercfg`. A plan Windows
hides on this PC (High or Ultimate performance) is copied the first time it's
asked for, and the copy is reused afterwards.

## Any other setting

`powercfg /query` lists every subgroup and setting with its GUID or alias:

```nix
power.settings = [
  { subgroup = "SUB_PROCESSOR"; setting = "PROCTHROTTLEMAX"; ac = 100; dc = 80; }
];
```

A setting you remove goes back to the value it had before nix-windows changed
it.
