# VCS group: git and git-adjacent tools.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.dotfiles.vcs = {
    git = {
      enable = lib.mkEnableOption "git";
      command.enable = lib.mkEnableOption ''
        the git command on Linux, also in homes where `git.enable` does not
        configure git
      '';
    };
  };

  imports = [
    ./gh.nix
    ./git.nix
    ./git-signing.nix
  ];

  config = lib.mkIf (config.dotfiles.vcs.git.command.enable && pkgs.stdenv.hostPlatform.isLinux) {
    home.packages = [ pkgs.git ];
  };
}
