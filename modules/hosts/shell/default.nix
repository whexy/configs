# Shell group: system shells. zsh is the primary user's login shell.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.shell;
in
{
  options.dotfiles.shell = {
    zsh.enable = lib.mkEnableOption "zsh as a system shell" // {
      default = true;
    };
    nushell.enable = lib.mkEnableOption "nushell as a system shell";
    userBinPath.enable = lib.mkEnableOption "the folders user installs land in, such as ~/.local/bin and ~/.cargo/bin, last on PATH";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.zsh.enable {
      programs.zsh = {
        enable = true;
        # /etc/zshrc's compinit dumps to $HOME and runs before ~/.zshrc; Home Manager
        # runs its own compinit against an XDG cache path instead.
        enableGlobalCompInit = false;
      };
    })
    (lib.mkIf cfg.userBinPath.enable {
      environment.extraInit = import ../../../lib/user-bin-path.nix;
    })
    (lib.mkIf cfg.nushell.enable {
      environment = {
        shells = [ pkgs.nushell ];
        systemPackages = [ pkgs.nushell ];
      };
    })
  ];
}
