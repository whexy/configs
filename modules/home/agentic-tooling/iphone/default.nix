# iPhone Use for every agent: its tools drive a tailnet phone through the
# WebDriverAgent each phone runs on its own.
{
  config,
  lib,
  pkgs,
  perSystem,
  flake,
  ...
}:
let
  package = perSystem.self.iphone-wda;
in
{
  config = lib.mkIf config.dotfiles.agenticTooling.iphoneUse.enable {
    home.packages = [ package ];

    # Read by both `iphone-wda` and the MCP selector.
    home.file.".config/iphone-wda/config.json".text = builtins.toJSON {
      phones = import ./phones.nix { inherit flake; };
      wda = {
        # The Apple development team that signs WebDriverAgent.
        teamId = "26DMRHRW6Z";
        # The runner installs as `<bundleId>.xctrunner`.
        bundleId = "dev.whexy.iphoneuse.wda";
        port = 8100;
        mjpegPort = 9100;
      };
    };

    dotfiles.agents = {
      skills = import ./skills.nix { inherit pkgs perSystem; };
      # iPhone Use behind a per-session phone choice; the tool names stay
      # iPhone Use's, so its usage skill applies unchanged.
      mcp.servers.iphone_use.command = "${package}/bin/iphone-use-select";
    };
  };
}
