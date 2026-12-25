# Disko partitions the disk layouts here share. Installed machines take their
# mounts from these, so a change applies to all of them at their next switch.
{
  esp = size: {
    inherit size;
    type = "EF00";
    content = {
      type = "filesystem";
      format = "vfat";
      mountpoint = "/boot";
      mountOptions = [ "umask=0077" ];
      extraArgs = [
        "-n"
        "NIXBOOT"
      ];
    };
  };

  ext4Root = {
    type = "filesystem";
    format = "ext4";
    mountpoint = "/";
    mountOptions = [ "noatime" ];
    extraArgs = [
      "-L"
      "NIXROOT"
    ];
  };
}
