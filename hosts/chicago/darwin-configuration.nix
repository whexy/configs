{ flake, hostName, ... }:
{
  dotfiles.autoUpgrade.enable = true;

  homebrew.casks = [ "obsidian" ];

  imports = flake.lib.darwinHost {
    system = "aarch64-darwin";
    inherit hostName;
    caps = [
      "base"
      "dev"
      "gui"
    ];
    modules = [ ./hardware.nix ];
  };

  system.stateVersion = 6;
}
