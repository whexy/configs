# base home cap preset: terminal essentials every user gets.
#
# Assigns dotfiles.* home options with lib.mkDefault; users and hosts can
# override individual options with plain assignments.
args@{ lib, ... }:
let
  osConfig = args.osConfig or null;
in
{
  dotfiles = {
    # The host switches an integrated home along with itself.
    autoUpgrade.enable = lib.mkDefault (osConfig == null);
    nix = {
      nh.enable = lib.mkDefault true;
      caches.enable = lib.mkDefault (osConfig == null);
      pinRegistry.enable = lib.mkDefault (osConfig == null);
      gc.enable = lib.mkDefault true;
    };
    tooling.essentials.enable = lib.mkDefault true;
    monitors.htop.enable = lib.mkDefault true;
    monitors.btop.enable = lib.mkDefault true;
    terminal = {
      tmux.enable = lib.mkDefault true;
      ghostty.terminfo.enable = lib.mkDefault true;
      rex.terminfo.enable = lib.mkDefault true;
    };
    ssh.client.enable = lib.mkDefault true;
    vcs.git.command.enable = lib.mkDefault true;
    shell.motd.enable = lib.mkDefault true;
    editor.neovim.enable = lib.mkDefault true;
  };

  programs.nix-index-database.comma.enable = lib.mkDefault true;
}
