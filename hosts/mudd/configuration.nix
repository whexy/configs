{ flake, hostName, ... }:
{
  imports = flake.lib.nixosHost {
    system = "x86_64-linux";
    inherit hostName;
    caps = [
      "base"
      "dev"
      "agent"
    ];
  };

  # Subnet router for the lab LAN, which ens18 sits on. `tailscale set` keeps
  # routes after the flag is dropped, so withdrawing them takes an explicit
  # empty `--advertise-routes=`.
  services.tailscale = {
    useRoutingFeatures = "server";
    extraSetFlags = [ "--advertise-routes=192.168.2.0/24" ];
  };

  dotfiles = {
    autoUpgrade.enable = true;
    virtualization.docker.pruneImagesAfter = "336h";
    agents.machineNote.repositories = "~/personal";
    platform.qemuGuest.enable = true;
    memory.diskSwap.size = 16;
    # Leaves about 17 of mudd's 48 GiB to the agents, Nix and the system.
    virtualization.docker.memoryCap = "65%";
  };

  system.stateVersion = "25.11";
}
