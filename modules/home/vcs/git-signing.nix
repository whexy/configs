# Use forwarded agents over SSH and the 1Password integration on local desktops.
args@{
  config,
  lib,
  pkgs,
  ...
}:
let
  osConfig = args.osConfig or null;
  cfg = config.dotfiles.vcs;
  localSigner =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "/Applications/1Password.app/Contents/MacOS/op-ssh-sign"
    else
      "${osConfig.programs._1password-gui.package}/bin/op-ssh-sign";
  signer = pkgs.writeShellScript "ssh-sign" ''
    if [ -n "''${SSH_CONNECTION:-}" ]; then
      exec ${pkgs.openssh}/bin/ssh-keygen "$@"
    fi
    exec ${lib.escapeShellArg localSigner} "$@"
  '';
in
{
  config =
    lib.mkIf
      (
        cfg.git.enable
        && (
          pkgs.stdenv.hostPlatform.isDarwin || (osConfig.dotfiles.security.onepasswordGui.enable or false)
        )
      )
      {
        programs.git.settings.gpg.ssh.program = toString signer;
      };
}
