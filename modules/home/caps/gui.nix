{ pkgs, lib, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
in
{
  dotfiles = {
    browser.firefox.agentAccess.enable = lib.mkDefault isDarwin;
    terminal.ghostty.enable = lib.mkDefault true;
    terminal.rex.enable = lib.mkDefault isDarwin;
    ssh.windowMultiplexing.enable = lib.mkDefault true;
    panel = {
      eww.enable = lib.mkDefault (!isDarwin);
      renpho.enable = lib.mkDefault true;
      sketchybar.enable = lib.mkDefault isDarwin;
    };
    editor.vscode.enable = lib.mkDefault true;
    clipboard.history.enable = lib.mkDefault true;
    desktop = {
      apps.enable = lib.mkDefault true;
      wallpaper.enable = lib.mkDefault true;
      xdg.enable = lib.mkDefault (!isDarwin);
      mako.enable = lib.mkDefault (!isDarwin);
      udiskie.enable = lib.mkDefault (!isDarwin);
      liveTranslate.enable = lib.mkDefault true;
    };
    t3code = {
      pair.enable = lib.mkDefault true;
      desktop.enable = lib.mkDefault true;
    };
    wm.niri.enable = lib.mkDefault (!isDarwin);
    wm.darwin.enable = lib.mkDefault isDarwin;
    launcher.vicinae.enable = lib.mkDefault (!isDarwin);
  };
}
