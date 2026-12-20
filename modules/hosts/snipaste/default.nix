{ lib, ... }:
{
  options.dotfiles.snipaste.enable = lib.mkEnableOption "the Snipaste screenshot app (macOS)";
}
