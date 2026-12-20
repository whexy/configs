{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.tooling.xcodes.enable {
    homebrew.casks = [ "xcodes-app" ];
  };
}
