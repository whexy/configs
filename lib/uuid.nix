# A UUID derived from the SHA-256 of a string, so the same string always gets
# the same one. Rex stores IDs made this way: changing it orphans them.
string:
let
  hash = builtins.hashString "sha256" string;
  part = start: len: builtins.substring start len hash;
in
"${part 0 8}-${part 8 4}-${part 12 4}-${part 16 4}-${part 20 12}"
