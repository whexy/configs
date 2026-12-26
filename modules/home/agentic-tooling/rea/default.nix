# REA, the reverse-engineering CLI, with its engines baked into its wrapper.
# Its MCP server is not registered: its 288 tools would be listed in every
# session. The skill points to the CLI and, for state between calls, rea-live.
{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.agenticTooling.rea;
  rea = import ./engines.nix {
    inherit pkgs lib perSystem;
  };
  reaLive = pkgs.writeShellApplication {
    name = "rea-live";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.mcporter
    ];
    runtimeEnv.REA_LIVE_SERVER = lib.getExe rea.package;
    text = builtins.readFile ./rea-live.sh;
  };
in
{
  config = lib.mkIf cfg.enable {
    home.packages = [
      rea.package
      reaLive
    ];
    home.sessionVariables = rea.sessionVariables;
    dotfiles.agents.skills = import ./skills.nix { inherit pkgs perSystem; };
  };
}
