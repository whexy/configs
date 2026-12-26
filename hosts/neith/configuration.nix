{ flake, hostName, ... }:
{
  imports = flake.lib.nixosHost {
    system = "x86_64-linux";
    inherit hostName;
    incusContainer = true;
    caps = [
      "base"
      "dev"
      "agent"
    ];
  };

  dotfiles = {
    autoUpgrade.enable = true;
    virtualization.docker.manyNetworks = true;
    # Shares venus's public IP with k8s-4 (41641) and zoozve (41643).
    network.tailscale.port = 41642;
    platform.incusContainer.nvidia.enable = true;
    virtualization.docker.pruneImagesAfter = "336h";
  };

  system.stateVersion = "26.05";
}
