{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
in
{
  config = lib.mkIf config.dotfiles.desktop.apps.enable {
    home.packages =
      with pkgs;
      [
        moonlight-qt
      ]
      ++ lib.optionals (!isDarwin) [
        brightnessctl
        nautilus # required by xdg-desktop-portal-gnome for FileChooser
        obsidian
        pavucontrol
        playerctl
        vlc
      ]
      ++ lib.optionals (!isDarwin && pkgs.stdenv.hostPlatform.system != "aarch64-linux") [
        zoom-us
      ];
  };
}
