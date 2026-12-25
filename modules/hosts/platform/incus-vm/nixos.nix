{ config, lib, ... }:
let
  cfg = config.dotfiles.platform.incusVm;
  inherit (config.dotfiles.host) hostName;
  diskParts = import ../../../../lib/disk-parts.nix;
  virtioGuest = import ../../../../lib/virtio-guest.nix;

  # All features the Incus 7 guest agent understands. The agent binary is
  # injected by the hypervisor at boot, so the hypervisor's Incus version
  # decides which features exist. Once a feature map exists the agent turns
  # off everything not listed as true, so a feature a later version adds is
  # off here until it is listed.
  #
  # The hypervisor is not trusted: off is what can execute commands, read
  # guest files (the agenix secrets under /run/agenix among them), reach
  # services that listen only on the guest's loopback, or see its state.
  agentFeatures = {
    guestapi = true; # /dev/incus API inside the guest
    exec = false; # incus exec
    files = false; # incus file push/pull
    mounts = true; # shared disk devices
    port-forward = false; # TCP from the hypervisor to guest ports, loopback included
    metrics = true; # OpenMetrics endpoint
    state = false; # OS/network state shown by incus list (incl. IPs)
  };
in
{
  config = lib.mkIf cfg.enable {
    disko = {
      imageBuilder.imageFormat = "qcow2";

      devices.disk.main = {
        type = "disk";
        device = "/dev/sda";
        imageName = hostName;
        imageSize = "32G";
        content = {
          type = "gpt";
          partitions = {
            ESP = diskParts.esp "512M";
            root = {
              size = "100%";
              content = {
                type = "luks";
                name = "crypted";
                # Supplied to the Disko image builder with --pre-format-files.
                # It is used only to create the image and is not stored in it.
                passwordFile = "/tmp/${hostName}-luks-passphrase";
                settings.allowDiscards = true;
                content = diskParts.ext4Root;
              };
            };
          };
        };
      };
    };

    boot = {
      initrd.luks.devices.crypted.crypttabExtraOpts = [ "tpm2-device=auto" ];

      loader.systemd-boot.enable = true;
      loader.efi.canTouchEfiVariables = true;

      # Incus exposes this console through `incus console <instance>`, so the
      # guest can be installed, unlocked, and recovered without VGA/SPICE.
      kernelParams = [
        "console=tty1"
        "console=ttyS0,115200n8"
      ];
      initrd = {
        inherit (virtioGuest) availableKernelModules kernelModules;
      };
    };

    services.qemuGuest.enable = true;
    virtualisation.incus.agent.enable = true;

    # Read once at agent startup; applies after incus-agent restart or reboot.
    environment.etc."incus-agent.yml".text = ''
      # Managed by NixOS via dotfiles.platform.incusVm.agent.features.
      features:
      ${lib.concatMapAttrsStringSep "\n" (
        name: value: "  ${name}: ${lib.boolToString value}"
      ) agentFeatures}
    '';
  };
}
