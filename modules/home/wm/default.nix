# WM group: window managers (niri on Linux, AeroSpace on macOS).
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  options.dotfiles.wm = {
    niri = {
      enable = lib.mkEnableOption "the niri Wayland compositor";
      idleLock.enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to lock the session after 5 minutes idle. The session still locks before suspend.";
      };
    };
    darwin.enable = lib.mkEnableOption "window management with AeroSpace on macOS";
  };

  imports = [
    inputs.niri.homeModules.niri
    ./niri.nix
    ./aerospace.nix
  ];

  config = {
    assertions = [
      {
        assertion = !config.dotfiles.wm.darwin.enable || pkgs.stdenv.hostPlatform.isDarwin;
        message = "dotfiles.wm.darwin can only be enabled on macOS.";
      }
    ];
  };
}
