{ lib }:
# The files below a directory whose relative path ends in `pattern`, but for
# its own default.nix. `exclude` drops paths by prefix or suffix,
# `excludeExact` by the whole path:
#   importDir ./. { }
#   importDir ./. { pattern = "default.nix"; exclude = [ "caps/" ]; }

dir:
{
  pattern ? ".nix",
  exclude ? [ ],
  excludeExact ? [ ],
}:

let
  inherit (lib)
    filter
    hasSuffix
    hasPrefix
    removePrefix
    ;

  allFiles = lib.filesystem.listFilesRecursive dir;
  dirStr = toString dir;
  toRelative = file: removePrefix "${dirStr}/" (toString file);
in
filter (
  file:
  let
    relPath = toRelative file;
  in
  hasSuffix pattern relPath
  && relPath != "default.nix"
  && !(lib.any (pat: hasPrefix pat relPath || hasSuffix pat relPath) exclude)
  && !(lib.elem relPath excludeExact)
) allFiles
