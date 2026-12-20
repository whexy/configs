# Each application declares its own cask alongside its other settings.
{ lib, ... }:
{
  options.dotfiles.homebrew = {
    enable = lib.mkEnableOption "Homebrew (macOS)";
  };
}
