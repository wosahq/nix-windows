# What the nix-windows CLI evaluates: the plan as a JSON string.
# NIXWIN_CONFIG names the configuration (see default.nix).
(import ./default.nix { }).planJSON
