{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.user;
  username = config.dotfiles.host.username;
in
{
  config = {
    users.mutableUsers = false;
    users.users.${username} = {
      isNormalUser = true;
      inherit (cfg) linger;
      description = username;
      hashedPassword = "$y$j9T$hS1I2iWez3k8r1EH6ZIKG.$rATY9sBbSiudRf7T5MOEWlLraL6WFY5K6uB0MZj3Q.4";
      shell = pkgs.zsh;
      extraGroups = [
        "wheel"
        "networkmanager"
        "docker"
        "incus-admin"
        "dialout"
      ];
      openssh.authorizedKeys.keys = flake.lib.sshKeys.authorized;
    };

    # systemd's soft limit of 1024 suits programs that call select(); dev
    # servers and file watchers run out of it.
    systemd.user.settings.Manager = lib.mkIf cfg.raiseOpenFiles.enable {
      DefaultLimitNOFILE = "65536:524288";
    };
    security.pam.loginLimits = lib.mkIf cfg.raiseOpenFiles.enable [
      {
        domain = username;
        type = "soft";
        item = "nofile";
        value = "65536";
      }
    ];
  };
}
