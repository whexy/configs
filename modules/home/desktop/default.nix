{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.dotfiles.desktop = {
    apps.enable = lib.mkEnableOption "desktop applications and controls for brightness, volume and playback";
    xdg.enable = lib.mkEnableOption "XDG user directories and default applications (Linux)";
    mako.enable = lib.mkEnableOption "the mako notification daemon (Wayland)";
    udiskie.enable = lib.mkEnableOption "automounting removable media with udiskie";
    wallpaper.enable = lib.mkEnableOption "desktop wallpaper";
    liveTranslate.enable = lib.mkEnableOption "live-translate, live speech translation into Chinese with my OpenAI key";
  };

  imports = [
    ./apps.nix
    ./mako.nix
    ./session.nix
    ./udiskie.nix
    ./wallpaper.nix
    ./live-translate.nix
  ];

  config = lib.mkIf config.dotfiles.desktop.xdg.enable {
    xdg = {
      userDirs = {
        enable = true;
        createDirectories = true;
      };

      mimeApps = {
        enable = true;
        defaultApplications = {
          "application/pdf" = "firefox.desktop";
          "inode/directory" = "org.gnome.Nautilus.desktop";
          "text/html" = "firefox.desktop";
          "x-scheme-handler/http" = "firefox.desktop";
          "x-scheme-handler/https" = "firefox.desktop";
        };
        defaultApplicationPackages = [ pkgs.vlc ];
      };
    };
  };
}
