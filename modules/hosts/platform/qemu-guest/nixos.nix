{ config, lib, ... }:
let
  cfg = config.dotfiles.platform.qemuGuest;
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
          boot = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [
                "fmask=0022"
                "dmask=0022"
              ];
              extraArgs = [
                "-n"
                "NIXBOOT"
              ];
            };
          };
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
