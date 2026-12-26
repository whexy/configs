{ lib, ... }:
{
  options.dotfiles.ssh = {
    server.enable = lib.mkEnableOption "the OpenSSH server, for key logins only and never as root";
    knownHosts.github.enable = lib.mkEnableOption "GitHub's SSH host key as known to every user, so a first connection asks nothing (NixOS)";
  };
}
