{
  inputs,
  flake,
  system,
  perSystem,
  ...
}:
let
  inherit (import ./lib/dev-tools.nix { inherit inputs flake; } system) pkgs treefmtEval preCommit;
in
pkgs.mkShell {
  packages = [
    pkgs.just
    pkgs.nixd
    # Python packages: interpreter with their dependencies, checker.
    perSystem.self.agent-settings.devPython
    pkgs.basedpyright
  ]
  ++ preCommit.enabledPackages
  ++ builtins.attrValues treefmtEval.config.build.programs;
  inherit (preCommit) shellHook;
}
