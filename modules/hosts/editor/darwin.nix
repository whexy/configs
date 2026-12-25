# Neovide via Homebrew cask: overlays/neovim-connect.nix changes the Neovim
# that nixpkgs' Neovide is built with, so no cache has it, and its test suite
# hangs when a Mac builds it. The home editor group still writes its settings.
{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.editor.neovide.enable {
    homebrew.casks = [ "neovide-app" ];
  };
}
