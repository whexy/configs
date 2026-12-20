{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.locale.metric.enable {
    system.defaults.NSGlobalDomain = {
      AppleTemperatureUnit = "Celsius";
      AppleMeasurementUnits = "Centimeters";
      AppleMetricUnits = 1;
    };
  };
}
