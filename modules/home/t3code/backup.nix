# A daily copy of the server's database. README.md says how to restore one.
{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.t3code;
  database = ".t3/userdata/statev2.sqlite";
in
{
  options.dotfiles.t3code.backup.enable = lib.mkEnableOption ''
    a daily backup of the T3 Code server's database into
    ~/.local/state/t3code-backups, compressed, of which the last three are
    kept (Linux only). It lies on the same disk, so it guards against a bad
    update or a damaged file, not against losing the disk'';

  config = lib.mkIf (cfg.enable && cfg.backup.enable && pkgs.stdenv.hostPlatform.isLinux) {
    systemd.user = {
      services.t3code-backup = {
        Unit = {
          Description = "Back up the T3 Code database";
          ConditionPathExists = "%h/${database}";
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${lib.getExe perSystem.self.t3code-backup} %h/${database} %S/t3code-backups";
          Nice = 19;
          CPUSchedulingPolicy = "idle";
          IOSchedulingClass = "idle";
          # Page cache counts too; without a bound the copy would push out
          # that of everything else.
          MemoryHigh = "1G";
        };
      };
      timers.t3code-backup = {
        Unit.Description = "Back up the T3 Code database daily";
        Timer = {
          OnCalendar = "04:30";
          RandomizedDelaySec = "30m";
          Persistent = true;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
