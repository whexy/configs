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
    # Shares mars's public IP with k8s-5 (41641) and phobos (41643).
    network.tailscale.port = 41642;
    platform.incusContainer.nvidia.enable = true;
    virtualization.docker.pruneImagesAfter = "336h";
    # mars's A100s.
    hardware.gpu.videoEncoder = false;
  };

  system.stateVersion = "26.05";
}
