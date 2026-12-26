args@{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.agents;
  settings = import ./config.nix {
    inherit pkgs lib;
    inherit (config.dotfiles.llmGateways) gateways;
    tailnet = config.dotfiles.llmGateways.tailnet.enable;
    access = config.dotfiles.cloudflareAccess.serviceToken;
    policy = flake.lib.agentPolicy;
    mcpServers = cfg.mcp.rendered.opencode;
    sessionStart = args.osConfig.dotfiles.agents.sessionStartCommand or null;
  };
in
{
  config = lib.mkIf cfg.enable {
    # The shared background server inherits the environment of the launch
    # that starts it, so it keeps that launch's prelude until `opencode
    # service restart`.
    dotfiles.agents.harnesses.opencode = {
      package = pkgs.llm-agents.opencode2;
      # The package installs its binary as `opencode2` to coexist with v1.
      binary = "opencode2";
      rules.file = ".config/opencode/AGENTS.md";
      skillsRoot = ".agents/skills";
    };

    home = {
      shellAliases.oc = "opencode";
      file.".config/opencode/opencode.json".text = builtins.toJSON settings;
    };
  };
}
