{ lib, ... }:
{
  options.dotfiles.t3code.testflightRunner.enable = lib.mkEnableOption ''
    a Darwin runner for whexy/t3code's nightly server, desktop and TestFlight builds,
    labelled t3-testflight'';
}
