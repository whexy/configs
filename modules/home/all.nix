# Each home selects its own capability presets through flake.lib.homeCapsModules.
{ flake, ... }:
{
  imports = flake.lib.importDir ./. {
    pattern = "default.nix";
    exclude = [ "caps/" ];
  };
}
