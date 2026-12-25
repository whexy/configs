{ lib, ... }:
{
  options.dotfiles.audio = {
    enable = lib.mkEnableOption "PipeWire audio stack (Linux)";
  };
}
