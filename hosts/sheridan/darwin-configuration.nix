{ flake, hostName, ... }:
{
  dotfiles = {
    system.autoUpgrade.enable = true;
    power.alwaysOn.enable = true;
    services = {
      openssh = {
        enable = true;
        hardened = true;
      };
      t3codeRunner.enable = true;
    };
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
