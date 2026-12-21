# craft, the CLI for the cluster's VM sandboxes (github:whexy/craft), with
# its agent skill. It holds no credentials: it reaches the cluster through
# ~/.kube/config (kube.nix) and reads each sandbox's SSH key from there.
{
  config,
  lib,
  pkgs,
  perSystem,
  flake,
  ...
}:
let
  # kubectx moves the current context to any cluster, and the sandboxes are
  # on clusters-work. A wrapper rather than a session variable, so agents
  # that services start get it too.
  craft = pkgs.writeShellScriptBin "craft" ''
    export CRAFT_CONTEXT="''${CRAFT_CONTEXT:-clusters-work}"
    exec ${lib.getExe perSystem.craft.craft} "$@"
  '';
in
{
  config = lib.mkIf config.dotfiles.tooling.craft.enable {
    home.packages = [ craft ];
    dotfiles.agents.skills = import ./skills.nix { inherit pkgs perSystem flake; };
  };
}
