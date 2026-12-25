# Shell group: system shells. zsh is the primary user's login shell.
{ lib, ... }:
{
  options.dotfiles.shell = {
    zsh.enable = lib.mkEnableOption "zsh as a system shell" // {
      default = true;
    };
    nushell.enable = lib.mkEnableOption "nushell as a system shell";
  };
}
