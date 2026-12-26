{ inputs, ... }:
{
  imports = [
    inputs.self.homeModules.standalone
  ]
  ++ inputs.self.lib.homeCapsModules [
    "base"
    "sysadmin"
  ];

  dotfiles = {
    tunnels.hostName = "b3srv0";
    # Someone else's machine, so it does not join the tailnet; the relay
    # publishes only the T3 server there, and its agents and upgrader reach
    # tailnet origins through it.
    tailnetRelay = {
      enable = true;
      hostName = "b3srv0-relay";
    };
  };

  home.homeDirectory = "/root";

  home.stateVersion = "26.05";
}
