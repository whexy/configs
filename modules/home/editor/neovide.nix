# Neovide GUI configuration (mirrors Ghostty's look & feel). Its paste keys
# and opacity are in the Neovim config (nvim/init.lua): Neovide also attaches
# to Neovim on other machines, and reads its opacity only from there.
args@{
  lib,
  pkgs,
  ...
}:
let
  osConfig = args.osConfig or null;
  style = import ../terminal/style.nix;
  macbookScreen = osConfig.dotfiles.hardware.display.macbookScreen or false;
in
{
  config = lib.mkIf (osConfig.dotfiles.editor.neovide.enable or false) {
    programs.neovide = {
      enable = true;
      # The system editor group installs the app as a Homebrew cask.
      package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin null;
      settings = {
        font = {
          normal = [ style.font ];
          # Neovide's font size is a float.
          size = 0.0 + style.fontSize macbookScreen;
        };
      };
    };
  };
}
