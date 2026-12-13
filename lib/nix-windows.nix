# Helpers shared by nix-windows modules, also passed to configurations as
# the `nwLib` module argument.
{ lib }:
let
  inherit (lib) hasPrefix removePrefix replaceStrings;

  hivePrefixes = [
    { from = "HKEY_CURRENT_USER"; to = "HKCU:"; }
    { from = "HKEY_LOCAL_MACHINE"; to = "HKLM:"; }
    { from = "HKEY_CLASSES_ROOT"; to = "HKCR:"; }
    { from = "HKEY_USERS"; to = "HKU:"; }
    { from = "HKCU:"; to = "HKCU:"; }
    { from = "HKLM:"; to = "HKLM:"; }
    { from = "HKCR:"; to = "HKCR:"; }
    { from = "HKU:"; to = "HKU:"; }
    { from = "HKCU"; to = "HKCU:"; }
    { from = "HKLM"; to = "HKLM:"; }
    { from = "HKCR"; to = "HKCR:"; }
    { from = "HKU"; to = "HKU:"; }
  ];
in
rec {
  # Typed registry values, for when a plain int/string/list is not enough:
  #   windows.registry."HKCU\\Software\\Foo".Size = nwLib.reg.qword 4294967296;
  reg = {
    dword = value: { type = "DWord"; inherit value; };
    qword = value: { type = "QWord"; inherit value; };
    string = value: { type = "String"; inherit value; };
    expandString = value: { type = "ExpandString"; inherit value; };
    multiString = value: { type = "MultiString"; inherit value; };
    # list of byte values, e.g. [ 0 255 16 ]
    binary = value: { type = "Binary"; inherit value; };
    # make sure the value is absent
    delete = { type = "Delete"; value = null; };
    # remove the whole key, subkeys included (the value name is ignored)
    deleteKey = { type = "DeleteKey"; value = null; };
    # overwrite some bytes inside an existing REG_BINARY value, leaving the
    # rest as it is (e.g. the taskbar's auto-hide flag in StuckRects3)
    patchBytes = offset: bytes: { type = "BinaryPatch"; value = { inherit offset bytes; }; };
  };

  types = {
    # lib.types.path, but also accepting Windows paths: nova-nix turns path
    # values into strings like "C:/Users/me/x", which lib.types.path refuses
    # because it wants a leading "/".
    path = lib.types.mkOptionType {
      name = "path";
      description = "path";
      descriptionClass = "noun";
      check = x: builtins.isPath x || (lib.isStringLike x && builtins.match "(/|[A-Za-z]:[/\\\\]).*" (toString x) != null);
      merge = lib.options.mergeEqualOption;
    };
  };

  # "HKEY_CURRENT_USER/Software/Foo" -> "HKCU:\Software\Foo"
  normaliseKey =
    key:
    let
      k = replaceStrings [ "/" ] [ "\\" ] key;
      match = lib.findFirst (p: hasPrefix p.from k) null hivePrefixes;
    in
    if match == null then
      throw "nix-windows: registry key `${key}` must start with HKCU, HKLM, HKCR or HKU"
    else
      match.to + "\\" + lib.removePrefix "\\" (removePrefix match.from k);

  # Writing anywhere but HKCU needs Administrator, and so does HKCU\Software\Policies
  # (users can only read their own policies).
  isMachineKey =
    key:
    let
      k = lib.toLower (normaliseKey key);
    in
    !(hasPrefix "hkcu:" k) || hasPrefix "hkcu:\\software\\policies" k;

  # A registry entry for windows.registryEntries when `value` is set (not null).
  #   regSet cfg.x "HKCU\\..." "Name" (v: if v then 1 else 0) { restartExplorer = true; }
  # `f` maps the option's value to a registry value (see toRegValue).
  regSet =
    value: key: name: f: extra:
    lib.optional (value != null) (toRegValue (f value) // { inherit key name; } // extra);

  b2i = b: if b then 1 else 0;
  notB = b: if b then 0 else 1;
  b2s = b: if b then "1" else "0";

  # "#RRGGBB" -> { r; g; b; }
  parseColor =
    s:
    let
      hex = lib.toLower (lib.removePrefix "#" s);
      digit =
        c:
        let
          i = lib.lists.findFirstIndex (x: x == c) null (lib.stringToCharacters "0123456789abcdef");
        in
        if i == null then throw "nix-windows: `${s}` is not a #RRGGBB colour" else i;
      byte = o: digit (builtins.substring o 1 hex) * 16 + digit (builtins.substring (o + 1) 1 hex);
    in
    if builtins.stringLength hex != 6 then
      throw "nix-windows: `${s}` is not a #RRGGBB colour"
    else
      { r = byte 0; g = byte 2; b = byte 4; };

  # Colour as the DWORD layouts Windows uses.
  colorABGR = s: let c = parseColor s; in 4278190080 + c.b * 65536 + c.g * 256 + c.r; # 0xFFBBGGRR
  colorARGB = alpha: s: let c = parseColor s; in alpha * 16777216 + c.r * 65536 + c.g * 256 + c.b;
  colorRGBString = s: let c = parseColor s; in "${toString c.r} ${toString c.g} ${toString c.b}";

  xmlEscape = lib.replaceStrings [ "&" "<" ">" "\"" "'" ] [ "&amp;" "&lt;" "&gt;" "&quot;" "&apos;" ];

  # Convert a value given in a configuration into { type; value; }.
  toRegValue =
    v:
    if builtins.isAttrs v then
      v
    else if builtins.isBool v then
      reg.dword (if v then 1 else 0)
    else if builtins.isInt v then
      reg.dword v
    else if builtins.isList v then
      reg.multiString v
    else
      reg.string v;

  # Windows paths in Nix strings: forward slashes are accepted and turned into
  # backslashes. `~` and %VARS% are expanded at activation time.
  winPath = p: replaceStrings [ "/" ] [ "\\" ] (toString p);
}
