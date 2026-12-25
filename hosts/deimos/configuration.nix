{ flake, hostName, ... }:
{
  imports = flake.lib.nixosHost {
    system = "x86_64-linux";
    inherit hostName;
    incusContainer = true;
    caps = [
      "base"
      "dev"
    ];
  };

  # Incus guest on mars, sharing its public IP with k8s-5 and the other
  # personal VM there; each node needs its own WireGuard port so the host's
  # masquerade keeps preserving it. k8s-5 holds the default 41641.
  dotfiles = {
    autoUpgrade.enable = true;
    network.tailscale.port = 41642;
    platform.incusContainer.nvidia.enable = true;
    virtualization.docker.pruneImagesAfter = "336h";
    # mars's A100s.
    hardware.gpu.videoEncoder = false;
  };

  # Harbor gives every trial a Docker network of its own, and Docker's default
  # pools hold about 30 networks, which capped deimos at a handful of trials.
  virtualisation.docker.daemon.settings.default-address-pools = [
    {
      base = "172.16.0.0/12";
      size = 24;
    }
  ];

  system.stateVersion = "26.05";
}
