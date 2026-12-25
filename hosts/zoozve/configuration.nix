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
    # Shares venus's public IP with k8s-4 (41641) and neith (41642).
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
