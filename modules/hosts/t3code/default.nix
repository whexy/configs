{ lib, ... }:
{
  options.dotfiles.t3code.testflightRunner.enable = lib.mkEnableOption ''
    a Darwin runner for whexy/t3code's nix-darwin and ios-testflight jobs,
    labelled t3-testflight'';
}
