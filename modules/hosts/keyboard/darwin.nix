{ config, lib, ... }:
let
  cfg = config.dotfiles.keyboard;
in
{
  config = {
    homebrew.casks = lib.mkIf cfg.karabiner.enable [ "karabiner-elements" ];
    system.defaults.NSGlobalDomain = lib.mkIf cfg.repeat.enable {
      ApplePressAndHoldEnabled = false;
      KeyRepeat = 2;
      InitialKeyRepeat = 15;
    };
  };
}
