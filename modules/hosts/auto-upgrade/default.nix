{ lib, ... }:
{
  options.dotfiles.autoUpgrade = import ../../../packages/dotfiles-upgraded/options.nix {
    inherit lib;
    subject = "host";

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/dotfiles-upgraded";
      readOnly = true;
      description = ''
        Where the daemon keeps its state and publishes its health signal,
        status.json. Fixed because NixOS's StateDirectory= creates it.
      '';
    };
  };
}
