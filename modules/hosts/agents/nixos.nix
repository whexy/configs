{
  config,
  lib,
  flake,
  ...
}:
{
  config = lib.mkIf config.dotfiles.agents.claude.managedSettings.enable {
    environment.etc."claude-code/managed-settings.d/50-dotfiles.json".text =
      builtins.toJSON flake.lib.agentPolicy.claude;
  };
}
