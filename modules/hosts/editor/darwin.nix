# Neovide via Homebrew cask: Hydra does not build nixpkgs' Neovide for
# aarch64-darwin, and its test suite hangs when a Mac builds it. The home
# editor group still writes its settings.
{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.editor.neovide.enable {
    homebrew.casks = [ "neovide-app" ];
  };
}
