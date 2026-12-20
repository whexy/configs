{ flake, hostName, ... }:
{
  imports = flake.lib.nixosHost {
    system = "x86_64-linux";
    inherit hostName;
    caps = [
      "base"
      "dev"
      "gui"
    ];
    modules = [
      ./disk-config.nix
      ./hardware.nix
    ];
  };

  services.fstrim.enable = true;
  services.fwupd.enable = true;

  dotfiles = {
    autoUpgrade.enable = true;
    gaming.enable = true;
  };
  system.stateVersion = "26.05";
}
