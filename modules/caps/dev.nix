# dev cap preset: machines used for development, with their services and
# toolchains.
#
# Options whose config only exists on one platform (e.g. virtualization on
# NixOS, nix.linuxBuilder on Darwin) are no-ops elsewhere, so one preset
# file serves both platforms.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
in
{
  dotfiles = {
    locale.timezone.enable = lib.mkDefault true;
    tooling.xcodes.enable = lib.mkDefault isDarwin;
    nix.optimise.enable = lib.mkDefault true;
    storage.tmpAging.enable = lib.mkDefault true;
    agents.claude.managedSettings.enable = lib.mkDefault true;
    security.onepassword.enable = lib.mkDefault true;
    network.tailscale = {
      enable = lib.mkDefault true;
      # The home T3 Code server publishes itself with `tailscale serve`.
      userOperator = lib.mkDefault true;
      ssh.enable = lib.mkDefault true;
    };
    homebrew.enable = lib.mkDefault true;
    shell = {
      nushell.enable = lib.mkDefault true;
      userBinPath.enable = lib.mkDefault true;
    };
    fonts.rendering.enable = lib.mkDefault true;
    monitoring = {
      nodeExporter.enable = lib.mkDefault true;
      beszel.enable = lib.mkDefault true;
    };
    nix.linuxBuilder.enable = lib.mkDefault true;
    compat = {
      fallbackTools.enable = lib.mkDefault true;
      nix-ld = {
        enable = lib.mkDefault true;
        browser.enable = lib.mkDefault true;
      };
      binfmt.enable = lib.mkDefault true;
    };
    security.passwordlessSudo.enable = lib.mkDefault true;
    network.networkmanager.enable = lib.mkDefault true;
    # On Darwin the gui cap publishes the Rex app's server.
    terminal.rex.tailnet.enable = lib.mkIf (!isDarwin) (lib.mkDefault true);
    # Keeps user services such as the T3 Code server up on headless hosts.
    user.linger = lib.mkDefault true;
    ssh.server.enable = lib.mkDefault true;
    # Agents drive Firefox headlessly. The home browser group follows this;
    # on Darwin the browser comes from a Homebrew cask.
    browser.firefox.automation.enable = lib.mkDefault true;
    virtualization = {
      docker = {
        enable = lib.mkDefault true;
        buildCacheLimit = lib.mkDefault "50GB";
        pruneImagesAfter = lib.mkDefault "336h";
        # Windows gives WSL its own network from the same range.
        manyNetworks = lib.mkDefault (!config.dotfiles.platform.wsl.enable);
        # A host whose other work needs more than the rest sets its own.
        memoryCap = lib.mkDefault "80%";
      };
      podman.enable = lib.mkDefault true;
      incus.enable = lib.mkDefault true;
    };
  };
}
