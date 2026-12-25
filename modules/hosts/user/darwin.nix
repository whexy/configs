{
  config,
  pkgs,
  flake,
  ...
}:
let
  username = config.dotfiles.host.username;
in
{
  config = {
    system.primaryUser = username;

    # Work around chsh on macOS.
    users.knownUsers = [ username ];
    users.users.${username} = {
      description = username;
      uid = 501;
      home = "/Users/${username}";
      shell = pkgs.zsh;
      openssh.authorizedKeys.keys = flake.lib.sshKeys.authorized;
    };
  };
}
