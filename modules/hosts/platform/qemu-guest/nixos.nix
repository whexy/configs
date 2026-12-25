{ config, lib, ... }:
let
  cfg = config.dotfiles.platform.qemuGuest;
  diskParts = import ../../../../lib/disk-parts.nix;
  virtioGuest = import ../../../../lib/virtio-guest.nix;
in
{
  config = lib.mkIf cfg.enable {
    boot = {
      loader.systemd-boot.enable = true;
      loader.efi.canTouchEfiVariables = true;

      initrd = {
        inherit (virtioGuest) availableKernelModules;
        kernelModules = virtioGuest.kernelModules ++ [ "virtio_gpu" ];
      };
    };

    services.qemuGuest.enable = true;

    disko.devices.disk.main = {
      type = "disk";
      device = "/dev/sda";
      content = {
        type = "gpt";
        partitions = {
          boot = diskParts.esp "512M";
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
              extraArgs = [
                "-L"
                "NIXROOT"
              ];
            };
          };
        };
      };
    };
  };
}
