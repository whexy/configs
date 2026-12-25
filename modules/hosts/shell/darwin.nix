{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.dotfiles.shell.zsh.enable {
    # Home Manager's p10k sets the prompt; skip loading the stock `suse` theme
    # that it would immediately replace.
    programs.zsh.promptInit = "";
    # Unlike NixOS, nix-darwin does not list the shells it installs.
    environment.shells = [
      pkgs.bash
      pkgs.zsh
    ];
  };
}
