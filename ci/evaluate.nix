# What ci/check.sh evaluates in its warm store, as one JSON value: Nix's
# parallel evaluator forces the attributes of a JSON result side by side, and
# the hosts share whatever they have in common.
{
  # A locked reference to this flake.
  ref,
  # Of checks, darwin, nixos and home, as in ci/check.sh.
  parts,
}:
let
  flake = builtins.getFlake ref;
  system = "x86_64-linux";
  has = part: builtins.elem part parts;
  when = condition: value: if condition then value else { };
  drvPaths = select: builtins.mapAttrs (_: value: (select value).drvPath);
  checks = flake.checks.${system};
  isHost = name: builtins.match "(nixos|darwin)-.*" name != null;
in
{
  configurations = {
    darwin = when (has "darwin") (drvPaths (host: host.system) flake.darwinConfigurations);
    nixos = when (has "nixos") (
      drvPaths (host: host.config.system.build.toplevel) flake.nixosConfigurations
    );
    home = when (has "home") (
      drvPaths (home: home.activationPackage) flake.legacyPackages.${system}.homeConfigurations
    );
  };
  checks = when (has "checks") (
    builtins.mapAttrs (_: check: "${check.drvPath} ${check.outPath}") (
      removeAttrs checks (builtins.filter isHost (builtins.attrNames checks))
    )
  );
  # What the announce step needs.
  rollout = when (has "checks") (
    with flake.lib.rollout;
    "${topic} ${builtins.concatStringsSep "," mldsaPublicKeys} ${
      flake.packages.${system}.dotfiles-upgraded.outPath
    }"
  );
}
