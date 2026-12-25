{ lib, ... }:
{
  options.dotfiles.agents.claude.managedSettings.enable =
    lib.mkEnableOption "the system-wide Claude Code policy (flake.lib.agentPolicy.claude)";
}
