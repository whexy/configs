{ lib, ... }:
{
  options.dotfiles.ssh.server = {
    enable = lib.mkEnableOption "the OpenSSH server";

    hardened = lib.mkEnableOption ''
      hardened OpenSSH settings for internet-facing hosts (no root login,
      no password authentication)'';
  };
}
