# Evaluate a flake without `nix flake` (nova-nix has no fetchTree/getFlake):
# read flake.lock, fetch every locked input (lib/flake-fetch.nix), and call
# each flake's `outputs` with its inputs and `self`, the way Nix does.
# `nix-windows flake lock` writes the lock file this reads; one written by
# upstream Nix works too.
#
#   import ./lib/flake.nix { src = /path/to/flake; }
#     -> the flake: its outputs, plus inputs, outPath and sourceInfo
#
# overrides: { <input name> = <path>; } replaces a top-level input by a local
# directory, as `--override-input` does.
{
  src,
  overrides ? { },
}:
let
  inherit (builtins)
    fromJSON readFile pathExists mapAttrs isList head tail substring
    hasAttr removeAttrs attrNames filter concatStringsSep
    ;

  fetchLocked = import ./flake-fetch.nix src;

  lockPath = src + "/flake.lock";
  lock =
    if pathExists lockPath then
      fromJSON (readFile lockPath)
    else
      { version = 7; root = "root"; nodes.root = { }; };

  # an input is a node key, or a `follows` path of input names from the root
  resolve = spec: if isList spec then follow lock.root spec else spec;
  follow =
    key: path:
    if path == [ ] then
      key
    else
      let
        node = lock.nodes.${key};
        next =
          node.inputs.${head path}
            or (throw "nix-windows flakes: `follows` path ${concatStringsSep "/" path} not found in flake.lock");
      in
      follow (resolve next) (tail path);

  rootInputs = lock.nodes.${lock.root}.inputs or { };

  nodes = mapAttrs (
    key: node:
    let
      isRoot = key == lock.root;
      overrideFor = filter (n: hasAttr n overrides && resolve rootInputs.${n} == key) (attrNames rootInputs);
      srcPath =
        if isRoot then src
        else if overrideFor != [ ] then overrides.${head overrideFor}
        else fetchLocked node.locked;
      dir = if isRoot then "" else node.locked.dir or node.original.dir or "";
      outPath = if dir == "" then srcPath else srcPath + "/${dir}";
      locked = if isRoot then { } else removeAttrs node.locked [ "dir" ];
      sourceInfo =
        locked
        // { outPath = srcPath; }
        // (if locked ? rev then { shortRev = substring 0 7 locked.rev; } else { });
      inputs = mapAttrs (_: spec: nodes.${resolve spec}) (node.inputs or { });
      flakeFile = import (outPath + "/flake.nix");
      outputs = flakeFile.outputs (inputs // { self = result; });
      result =
        outputs
        // sourceInfo
        // {
          inherit inputs outputs sourceInfo outPath;
          _type = "flake";
        };
    in
    if isRoot || (node.flake or true) then result else sourceInfo // { inherit outPath; }
  ) lock.nodes;

  rootFlake = import (src + "/flake.nix");
  declared = attrNames (rootFlake.inputs or { });
  missing = filter (n: !(hasAttr n rootInputs)) declared;
in
if missing != [ ] then
  throw "nix-windows flakes: flake.lock has no entry for ${concatStringsSep ", " missing}; run `nix-windows flake lock`"
else
  nodes.${lock.root}
