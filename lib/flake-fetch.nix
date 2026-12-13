# Fetch a locked flake input (an attrset as in flake.lock's `locked`) with
# the fetchers nova-nix has. `base` is the directory relative `path` inputs
# are resolved against.
base: l:
let
  inherit (builtins) match head substring fetchTarball fetchGit;

  pin = if l ? narHash then { sha256 = l.narHash; } else { };

  # "C:/x", "C:\x" and drive-less "/x" all become path values
  absPath =
    p:
    let
      drive = match "[A-Za-z]:[/\\\\](.*)" p;
    in
    if drive != null then /. + ("/" + head drive) else /. + p;

  isAbs = p: substring 0 1 p == "/" || match "[A-Za-z]:[/\\\\].*" p != null;

  ghRef = l.rev or l.ref or "HEAD";
in
if l.type == "github" then
  fetchTarball ({ url = "https://${l.host or "github.com"}/${l.owner}/${l.repo}/archive/${ghRef}.tar.gz"; } // pin)
else if l.type == "gitlab" then
  fetchTarball ({ url = "https://${l.host or "gitlab.com"}/api/v4/projects/${l.owner}%2F${l.repo}/repository/archive.tar.gz?sha=${ghRef}"; } // pin)
else if l.type == "sourcehut" then
  fetchTarball ({ url = "https://${l.host or "git.sr.ht"}/${l.owner}/${l.repo}/archive/${ghRef}.tar.gz"; } // pin)
else if l.type == "tarball" then
  fetchTarball ({ inherit (l) url; } // pin)
else if l.type == "git" then
  fetchGit (
    { inherit (l) url; }
    // (if l ? rev then { inherit (l) rev; } else { })
    // (if l ? ref then { inherit (l) ref; } else { })
    // (if l.submodules or false then { submodules = true; } else { })
  )
else if l.type == "path" then
  (if isAbs l.path then absPath l.path else base + ("/" + l.path))
else
  throw "nix-windows flakes: inputs of type `${l.type}` aren't supported (github, gitlab, sourcehut, tarball, git and path are)"
