{ lib, ... }:
{
  options.dotfiles.gaming.enable = lib.mkEnableOption "Steam, with its remote play and dedicated server ports open (NixOS)";
}
