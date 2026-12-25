# Automount daemon for removable media using UDisks2 (Linux only).
{
  config,
  lib,
  ...
}:
let
  cfg = config.dotfiles.desktop;
in
{
  config = lib.mkIf cfg.udiskie.enable {
    services.udiskie.enable = true;

    xsession.preferStatusNotifierItems = true;
  };
}
