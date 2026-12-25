let
  diskParts = import ../../lib/disk-parts.nix;
in
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-Samsung_SSD_990_EVO_Plus_1TB_S7U5NJ0Y934729L";
    content = {
      type = "gpt";
      partitions = {
        ESP = diskParts.esp "1G";
        root = {
          size = "100%";
          content = diskParts.ext4Root;
        };
      };
    };
  };
}
