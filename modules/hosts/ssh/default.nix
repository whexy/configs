{ lib, ... }:
{
  options.dotfiles.ssh.server.enable =
    lib.mkEnableOption "the OpenSSH server, for key logins only and never as root";
}
