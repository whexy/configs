# Every home of the flake: for each host name, a lazy list of its homes, so
# a reader can leave a host unevaluated. `os` is the configuration of the
# system a home belongs to, null for a standalone home. Those are read from
# x86_64-linux, the only system they run on.
{ lib, self }:
let
  systemHomes =
    kind:
    lib.mapAttrs (
      host: system:
      lib.mapAttrsToList (user: home: {
        inherit
          host
          user
          kind
          home
          ;
        os = system.config;
      }) system.config.home-manager.users
    );

  standaloneHomes = lib.groupBy (home: home.host) (
    lib.mapAttrsToList (
      name: configuration:
      let
        parts = lib.splitString "@" name;
      in
      {
        host = lib.last parts;
        user = lib.head parts;
        kind = "standalone";
        home = configuration.config;
        os = null;
      }
    ) self.legacyPackages.x86_64-linux.homeConfigurations
  );
in
systemHomes "nixos" self.nixosConfigurations
// systemHomes "darwin" self.darwinConfigurations
// standaloneHomes
