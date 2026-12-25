{
  config,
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
  };
}
