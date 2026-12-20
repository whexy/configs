# Launcher group: desktop command palette / application launcher.
args@{ lib, ... }:
{
  options.dotfiles.launcher = {
    vicinae.enable = lib.mkEnableOption "the Vicinae launcher (Linux)";
    alfred = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = args.osConfig.dotfiles.launcher.alfred.enable or false;
        defaultText = lib.literalExpression "osConfig.dotfiles.launcher.alfred.enable or false";
        description = "Whether to enable Alfred workflows from this repository (macOS).";
      };
      workflows = lib.mkOption {
        type = lib.types.attrsOf lib.types.path;
        default = { };
        description = "Alfred workflows by name, each a directory holding the workflow's info.plist.";
      };
    };
  };

  imports = [
    ./alfred.nix
    ./vicinae.nix
  ];
}
