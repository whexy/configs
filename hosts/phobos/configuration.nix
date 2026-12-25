{ flake, hostName, ... }:
{
  imports = flake.lib.nixosHost {
    system = "x86_64-linux";
    inherit hostName;
    caps = [
      "base"
      "dev"
    ];
  };

  dotfiles = {
    autoUpgrade.enable = true;
    # Shares mars's public IP with k8s-5 (41641) and deimos (41642).
    network.tailscale.port = 41643;
    platform.incusVm = {
      enable = true;
      untrustedHypervisor = true;
      encryptedDisk = {
        enable = true;
        tpm.enable = true;
      };
    };
  };

  system.stateVersion = "26.05";
}
