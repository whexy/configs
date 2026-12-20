# gui cap preset: machines expected to have GUI environments.
{ lib, pkgs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
in
{
  dotfiles = {
    locale.metric.enable = lib.mkDefault isDarwin;
    desktop.enable = lib.mkDefault true;
    # The home t3-pair client finds T3 Code servers on the tailnet.
    network.tailscale.enable = lib.mkDefault true;
    terminal.rex.tailnet.enable = lib.mkIf isDarwin (lib.mkDefault true);
    fonts.enable = lib.mkDefault true;
    # The home editor group follows this; on Darwin it also installs the
    # Neovide Homebrew cask.
    editor.neovide.enable = lib.mkDefault true;
    # Boot and shutdown progress on the console; only has an effect on NixOS.
    boot.bootvine.enable = lib.mkDefault true;
    # The home browser group follows this; on Darwin it also installs the
    # Firefox Homebrew cask.
    browser.firefox.enable = lib.mkDefault true;
    # PipeWire audio stack; only has an effect on NixOS.
    audio.enable = lib.mkDefault true;
    # OBS Studio (with its virtual camera on NixOS), and the home streaming
    # tools.
    streaming.enable = lib.mkDefault true;
    keyboard = {
      # Kanata remapper; only has an effect on NixOS.
      kanata.enable = lib.mkDefault true;
      # The home keyboard group configures whichever of these the platform
      # has: fcitx5 on Linux, the Karabiner-Elements Homebrew cask on macOS.
      fcitx5.enable = lib.mkDefault (!isDarwin);
      # Macs dictate with WeType itself.
      dictation.enable = lib.mkDefault (!isDarwin);
      repeat.enable = lib.mkDefault isDarwin;
      karabiner.enable = lib.mkDefault isDarwin;
    };
    launcher = {
      alfred.enable = lib.mkDefault isDarwin;
      inputServer.enable = lib.mkDefault true;
    };
    snipaste.enable = lib.mkDefault isDarwin;
    security = {
      # Desktop authentication services; only have an effect on NixOS.
      keyring.enable = lib.mkDefault true;
      soteria.enable = lib.mkDefault true;
      # The 1Password app, which home git signs with on Linux.
      onepasswordGui.enable = lib.mkDefault true;
      # Touch ID / Apple Watch sudo; only has an effect on Darwin.
      biometricSudo.enable = lib.mkDefault true;
      # swaylock PIN unlock, inert until `lock-pin set`; only has an effect on NixOS.
      lockPin.enable = lib.mkDefault true;
    };
    # Homebrew casks; only has an effect on Darwin.
    homebrew.enable = lib.mkDefault true;
  };
}
