{ config, lib, ... }:
let
  cfg = config.dotfiles.homebrew;
in
{
  config = lib.mkIf cfg.enable {
    homebrew = {
      enable = true;
      onActivation = {
        autoUpdate = true;
        upgrade = true;
        cleanup = "zap";
        # Lets a cask replace an app already in /Applications at another
        # version, which would otherwise fail `brew bundle` on a new Mac.
        extraFlags = [ "--force" ];
        # Self-updating casks are left to their own updaters. Homebrew's
        # upgrade of them can need sudo (pkg installers, uninstall steps under
        # /Library), which the unattended auto-upgrade cannot answer, and a
        # failed `brew bundle` aborts the rest of activation.
        extraEnv.HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS = "1";
      };
    };
  };
}
