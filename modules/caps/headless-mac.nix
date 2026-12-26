# headless-mac cap preset: an unattended Mac (Mac mini, Mac Studio) that
# agents work on through T3 Code, running the iOS simulators and releases
# but compiling nothing else itself. Darwin only.
{ lib, ... }:
{
  dotfiles = {
    locale.timezone.enable = lib.mkDefault true;
    power.alwaysOn.enable = lib.mkDefault true;
    ssh.server.enable = lib.mkDefault true;
    tooling.xcodes.enable = lib.mkDefault true;
    nix.optimise.enable = lib.mkDefault true;
    agents.claude.managedSettings.enable = lib.mkDefault true;
    security.onepassword.enable = lib.mkDefault true;
    network.tailscale = {
      enable = lib.mkDefault true;
      # The home T3 Code server publishes itself with `tailscale serve`.
      userOperator = lib.mkDefault true;
      ssh.enable = lib.mkDefault true;
    };
    homebrew.enable = lib.mkDefault true;
    shell.nushell.enable = lib.mkDefault true;
    monitoring = {
      nodeExporter.enable = lib.mkDefault true;
      beszel.enable = lib.mkDefault true;
    };
  };
}
