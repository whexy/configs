# Editor group: system integration for editors Home Manager configures.
{ lib, ... }:
{
  options.dotfiles.editor.neovide.enable = lib.mkEnableOption "Neovide (Neovim GUI)";
}
