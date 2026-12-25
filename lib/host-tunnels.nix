# Every tunnel a home declares in dotfiles.tunnels.services, by tunnel name:
# its public name and the home that runs it. terraform/tunnels creates one for
# each, whether or not the home runs it yet (dotfiles.tunnels.enable).
# A home missing from `homes` would have its tunnel planned for removal.
{ lib, homes }:
let
  entries = lib.concatMap (
    {
      host,
      user,
      home,
      ...
    }:
    lib.mapAttrsToList (_: service: {
      name = service.tunnel;
      value = {
        home = "${user}@${host}";
        inherit (service) hostname;
      };
    }) home.dotfiles.tunnels.services
  ) (lib.concatLists (lib.attrValues homes));

  duplicates = lib.filter (name: lib.count (e: e.name == name) entries > 1) (
    lib.unique (map (e: e.name) entries)
  );
in
assert lib.assertMsg (
  duplicates == [ ]
) "tunnels declared by more than one home: ${lib.concatStringsSep ", " duplicates}";
lib.listToAttrs entries
