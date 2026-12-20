{ config, lib, ... }:
{
  options.dotfiles.locale.timezone.enable =
    lib.mkEnableOption "the dotfiles timezone (America/Los_Angeles)";
  options.dotfiles.locale.metric.enable =
    lib.mkEnableOption "metric units and Celsius temperatures (macOS)";

  config = lib.mkIf config.dotfiles.locale.timezone.enable {
    time.timeZone = "America/Los_Angeles";
  };
}
