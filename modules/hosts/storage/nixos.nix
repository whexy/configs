{ config, lib, ... }:
let
  cfg = config.dotfiles.storage;
  inherit (config.dotfiles.host) username;
  user = config.users.users.${username};
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.diskHealth.enable {
      services.smartd.enable = true;
      services.btrfs.autoScrub.enable = lib.any (fs: fs.fsType == "btrfs") (
        lib.attrValues config.fileSystems
      );
    })

    (lib.mkIf cfg.homeSnapshots.enable {
      assertions = [
        {
          assertion = (config.fileSystems."/home".fsType or null) == "btrfs";
          message = "dotfiles.storage.homeSnapshots needs /home to be a btrfs subvolume of its own.";
        }
      ];
      services.btrbk.instances.home = {
        onCalendar = "hourly";
        settings = {
          snapshot_preserve_min = "latest";
          snapshot_preserve = "24h 3d";
          volume."/home" = {
            snapshot_dir = ".snapshots";
            subvolume.".".snapshot_name = "home";
          };
        };
      };
      # A snapshot stops at the subvolumes inside it.
      systemd.tmpfiles.rules = [
        "d /home/.snapshots 0755 root root -"
        # Before the next line, which would create a missing home as root's.
        "d ${user.home} ${user.homeMode} ${username} ${user.group} -"
        "v ${user.home}/.cache 0755 ${username} ${user.group} -"
      ];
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
