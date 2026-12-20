{ lib, ... }:
{
  options.dotfiles.t3code.testflightRunner.enable = lib.mkEnableOption ''
    a GitHub Actions runner for whexy/t3code's ios-testflight job (Darwin
    only), labelled t3-testflight'';
}
