{ lib, ... }:
{
  options.dotfiles.launcher = {
    alfred.enable = lib.mkEnableOption "the Alfred launcher (macOS)";
    inputServer.enable = lib.mkEnableOption "the privileged Vicinae input server (Linux)";
  };
}
