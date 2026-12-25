# Security group: sudo, 1Password, biometric and PIN unlock.
{ config, lib, ... }:
{
  options.dotfiles.security = {
    passwordlessSudo.enable = lib.mkEnableOption "passwordless sudo for the wheel group";
    onepassword.enable = lib.mkEnableOption "1Password system integration (CLI)";
    onepasswordGui.enable = lib.mkEnableOption "1Password GUI (Linux: _1password-gui; macOS: Homebrew cask)";
    keyring.enable = lib.mkEnableOption "GNOME Keyring (Secret Service portal for apps, Linux)";
    soteria.enable = lib.mkEnableOption "Soteria graphical Polkit authentication agent (Linux)";
    biometricSudo.enable = lib.mkEnableOption "Touch ID / Apple Watch authentication for sudo";
    lockPin.enable = lib.mkEnableOption "PIN unlock for swaylock, set with `lock-pin set` (Linux)";
  };

  config.programs._1password.enable = lib.mkIf config.dotfiles.security.onepassword.enable true;
}
