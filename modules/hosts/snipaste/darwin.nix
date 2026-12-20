{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.snipaste.enable {
    homebrew.casks = [ "snipaste" ];
  };
}
