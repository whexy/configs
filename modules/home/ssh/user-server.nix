# An sshd run by this user, for a server whose own sshd is too old for the
# owner's mldsa44 login key and belongs to other admins too. It listens on
# loopback alone, logs in only this user, and needs no root.
{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.ssh.userServer;
  sshd = lib.getExe' pkgs.openssh "sshd";
  authorizedKeys = pkgs.writeText "authorized-keys" (lib.concatLines flake.lib.sshKeys.authorized);

  # The algorithms and timeouts are those of modules/hosts/ssh/nixos.nix.
  sshdConfig = pkgs.writeTextFile {
    name = "user-sshd-config";
    text = ''
      AllowUsers ${config.home.username}
      AuthorizedKeysFile ${authorizedKeys}
      # It would refuse the store, which its build group can write to.
      StrictModes no
      UsePAM no
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PubkeyAcceptedAlgorithms ssh-mldsa44-ed25519,rsa-sha2-512,rsa-sha2-256
      RequiredRSASize 3072
      ClientAliveInterval 30
      ClientAliveCountMax 3
      X11Forwarding no
      PrintMotd no
      Subsystem sftp internal-sftp
    '';
    checkPhase = ''
      ${sshd} -G -f $target >/dev/null
    '';
  };

  # What PAM and logind give a session of the system's sshd.
  sessionEnv = lib.concatStringsSep " " [
    "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin:/nix/var/nix/profiles/default/bin"
    "LANG=en_US.UTF-8"
    "XDG_RUNTIME_DIR=%t"
    "DBUS_SESSION_BUS_ADDRESS=unix:path=%t/bus"
  ];
in
{
  options.dotfiles.ssh.userServer = {
    enable = lib.mkEnableOption "an sshd of this user's own on loopback, reached through the tailnet relay";
    hostName = lib.mkOption {
      type = lib.types.str;
      example = "venus";
      description = "Which of `flake.lib.sshKeys.userServerHosts` this is; `secrets/ssh-host/<hostName>.age` is its host key.";
    };
    address = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "127.0.0.1:47322";
      description = "Address the server listens on.";
    };
  };

  config = lib.mkIf cfg.enable {
    age.secrets.ssh-host-key.file = ../../../secrets/ssh-host + "/${cfg.hostName}.age";

    dotfiles.linger.enable = lib.mkDefault true;

    # systemd holds the port, so no other user of the server can take it, and
    # starts one sshd for each connection, so a switch cuts no session.
    systemd.user.sockets.user-sshd = {
      Unit.Description = "This user's own sshd";
      Socket = {
        ListenStream = cfg.address;
        Accept = true;
        # Any user can connect, and a burst would otherwise stop the socket.
        TriggerLimitIntervalSec = 0;
      };
      Install.WantedBy = [ "sockets.target" ];
    };

    systemd.user.services."user-sshd@" = {
      Unit = {
        Description = "This user's own sshd, one connection";
        # Not Wants, which would decrypt every secret again for each connection.
        After = [ "agenix.service" ];
        CollectMode = "inactive-or-failed";
        X-SwitchMethod = "keep-old";
      };
      Service = {
        # systemd expands the literal ''${XDG_RUNTIME_DIR} in the key's path.
        ExecStart = ''-${sshd} -i -e -f ${sshdConfig} -h ${config.age.secrets.ssh-host-key.path} -o "SetEnv=${sessionEnv}"'';
        StandardInput = "socket";
        StandardError = "journal";
        # What a session leaves running, such as tmux, outlives it.
        KillMode = "process";
        OOMPolicy = "continue";
      };
    };
  };
}
