{ config, lib, ... }:
let
  cfg = config.dotfiles.storage;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.diskHealth.enable {
      services.smartd.enable = true;
      services.btrfs.autoScrub = {
        enable = lib.any (fs: fs.fsType == "btrfs") (lib.attrValues config.fileSystems);
        interval = "monthly";
      };
    })

    # systemd's own rule has the same 10 days but counts a directory's access
    # time, which any `du` or `find` over /tmp renews, so directories never
    # expire. "abcmBM" is its default without that one. This rule wins because
    # NixOS writes it to 00-nixos.conf, which sorts before systemd's tmp.conf.
    (lib.mkIf cfg.tmpAging.enable {
      systemd.tmpfiles.rules = [ "q /tmp 1777 root root abcmBM:10d" ];
    })
  ];
}
