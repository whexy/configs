{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.launcher.alfred.enable {
    homebrew.casks = [ "alfred" ];
  };
}
