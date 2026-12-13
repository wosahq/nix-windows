# What `nix-windows --flake REF#NAME` evaluates:
#
#   nova-nix eval --raw --extra-experimental-features flakes eval-flake.nix \
#     --argstr flake C:/Users/me/dotfiles --argstr name my-pc
#
# flake  a local directory, or a flake reference such as github:me/dotfiles
# name   the windowsConfigurations entry; "" picks `host`, else the only one
# what   "plan"   the configuration's plan as JSON (the default)
#        "names"  the names in windowsConfigurations, as JSON
#        "inputs" the flake's declared inputs, for `nix-windows flake lock`
#        "fetch"  fetch the locked input in $NIXWIN_FLAKE_LOCKED; its path and inputs
#
# $NIXWIN_FLAKE_OVERRIDES: JSON { "<input>": "<dir>" }, as --override-input
{
  flake,
  name ? "",
  host ? "",
  what ? "plan",
}:
let
  inherit (builtins)
    match head attrNames hasAttr toJSON concatStringsSep mapAttrs isString isAttrs fromJSON
    getEnv length
    ;

  absPath =
    p:
    let
      drive = match "[A-Za-z]:[/\\\\](.*)" p;
    in
    if drive != null then /. + ("/" + head drive) else /. + p;

  isLocal = match "[A-Za-z]:[/\\\\].*" flake != null || match "/.*" flake != null;

  # a remote flake is fetched as it is now (not locked); its own flake.lock
  # pins its inputs
  src = if isLocal then absPath flake else import ./lib/flake-fetch.nix /. (builtins.parseFlakeRef flake);

  envJSON = var: default: let v = getEnv var; in if v == "" then default else fromJSON v;

  f = import ./lib/flake.nix {
    inherit src;
    overrides = mapAttrs (_: absPath) (envJSON "NIXWIN_FLAKE_OVERRIDES" { });
  };

  configs = f.windowsConfigurations or { };
  names = attrNames configs;

  chosen =
    if name != "" then name
    else if hasAttr host configs then host
    else if length names == 1 then head names
    else throw (
      "nix-windows: say which configuration to use, as ${flake}#NAME"
      + (if names == [ ] then " (the flake has no windowsConfigurations)" else "; there are: ${concatStringsSep ", " names}")
    );

  config =
    if hasAttr chosen configs then
      configs.${chosen}
    else
      throw (
        "nix-windows: the flake at ${flake} has no windowsConfigurations.\"${chosen}\""
        + (if names == [ ] then " (it has no windowsConfigurations at all)" else "; it has: ${concatStringsSep ", " names}")
      );

  # the declared inputs of a flake.nix, with their references parsed, for
  # the lock command; `dir` is the flake's own directory
  inputsOf =
    dir:
    let
      ff = import (dir + "/flake.nix");
      norm =
        _: i:
        let
          i' = if isString i then { url = i; } else i;
          ref =
            if i' ? url then builtins.parseFlakeRef i'.url
            else if i' ? type then removeAttrs i' [ "inputs" "flake" "follows" ]
            else null;
        in
        {
          inherit ref;
          flake = i'.flake or true;
          follows = i'.follows or null;
          inputs = mapAttrs (_: v: { follows = if isAttrs v then v.follows or null else null; }) (i'.inputs or { });
        };
    in
    mapAttrs norm (ff.inputs or { });
in
if what == "names" then
  toJSON names
else if what == "inputs" then
  toJSON (inputsOf src)
else if what == "fetch" then
  let
    l = envJSON "NIXWIN_FLAKE_LOCKED" { };
    p = import ./lib/flake-fetch.nix src l;
    d = if l ? dir then p + "/${l.dir}" else p;
    isFlake = builtins.pathExists (d + "/flake.nix");
  in
  toJSON {
    path = toString p;
    inputs = if isFlake then inputsOf d else { };
    inherit isFlake;
  }
else
  config.planJSON
