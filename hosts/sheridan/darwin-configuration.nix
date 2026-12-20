{ flake, hostName, ... }:
{
  dotfiles = {
    autoUpgrade.enable = true;
    power.alwaysOn.enable = true;
    ssh.server = {
      enable = true;
      hardened = true;
    };
    t3code.testflightRunner.enable = true;
    network = {
      # Ethernet (en0) gives sheridan a public campus address; en1 is Wi-Fi.
      tailscaleOnly.interfaces = [
        "en0"
        "en1"
      ];
    };
  };

  imports = flake.lib.darwinHost {
    system = "aarch64-darwin";
    inherit hostName;
    caps = [
      "base"
      "dev-lite"
      "gui"
    ];
    modules = [ ./hardware.nix ];
  };

  system.stateVersion = 6;
}
