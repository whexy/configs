{
  lib,
  config,
  ...
}:
let
  cfg = config.dotfiles.monitors;
in
{
  config = lib.mkIf cfg.htop.enable {
    programs.htop = {
      enable = true;
      settings = {
        fields = with config.lib.htop.fields; [
          PID
          USER
          PRIORITY
          NICE
          M_SIZE
          M_RESIDENT
          M_SHARE
          STATE
          PERCENT_CPU
          PERCENT_MEM
          TIME
          IO_RATE
          COMM
        ];
        show_thread_names = 1;
        show_program_path = 0;
        highlight_base_name = 1;
        highlight_changes = 1;
        highlight_changes_delay_secs = 3;
        color_scheme = 6;
        delay = 10;
      }
      // (
        with config.lib.htop;
        leftMeters [
          (bar "CPU")
          (bar "Memory")
          (text "DiskIO")
          (text "NetworkIO")
        ]
      )
      // (
        with config.lib.htop;
        rightMeters [
          (text "Tasks")
          (text "LoadAverage")
          (text "Uptime")
          (text "Systemd")
        ]
      );
    };
  };
}
