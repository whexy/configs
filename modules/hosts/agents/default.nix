{ lib, ... }:
{
  options.dotfiles.agents.claude.managedSettings.enable =
    lib.mkEnableOption "system-wide Claude Code settings for Nix store access and prompt caching";
}
