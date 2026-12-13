# The option reference for the docs site, as JSON. `nix-windows docs`
# evaluates this and writes docs/options.json.
let
  nw = import ../default.nix { configuration = { }; };
  inherit (nw) lib;

  root = toString ./..;
  rel = p: lib.removePrefix (root + "/") (toString p);

  # defaults and examples come as { _type = "literalExpression"; text; } or
  # { _type = "literalMD"; text; }
  text = v: if v == null then null else if builtins.isAttrs v && v ? text then v.text else builtins.toJSON v;

  visible = o: (o.visible or true) != false && !(o.internal or false);
  # _module.args is the module system's own, not something to set here
  opts = lib.filter (o: visible o && !(lib.hasPrefix "_module." o.name)) (lib.optionAttrSetToDocList nw.options);
in
builtins.toJSON (
  map (o: {
    inherit (o) name;
    type = o.type or "unspecified";
    readOnly = o.readOnly or false;
    description = o.description or "";
    default = text (o.default or null);
    example = text (o.example or null);
    declarations = map rel (o.declarations or [ ]);
  }) opts
)
