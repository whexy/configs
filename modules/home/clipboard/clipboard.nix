{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf (config.dotfiles.clipboard.history.enable && pkgs.stdenv.hostPlatform.isLinux) {
    # Keeps a selection after the app that offered it exits. The history
    # itself is Vicinae's.
    services.wl-clip-persist.enable = true;
  };
}
