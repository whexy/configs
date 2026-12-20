{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.storage.diskHealth.enable {
    services.smartd.enable = true;
    services.btrfs.autoScrub = {
      enable = lib.any (fs: fs.fsType == "btrfs") (lib.attrValues config.fileSystems);
      interval = "monthly";
    };
  };
}
