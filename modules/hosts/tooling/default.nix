{ lib, ... }:
{
  options.dotfiles.tooling = {
    xcodes.enable = lib.mkEnableOption "the Xcodes app for installing and switching Xcode versions (macOS)";
  };
}
