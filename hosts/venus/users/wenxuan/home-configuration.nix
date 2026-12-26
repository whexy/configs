{ inputs, ... }:
{
  imports = [
    inputs.self.homeModules.standalone
    inputs.self.homeModules.shared-server
  ]
  ++ inputs.self.lib.homeCapsModules [
    "base"
    "dev"
  ];

  dotfiles = {
    hardware.gpu.vendor = "nvidia";
    tunnels.hostName = "venus";
  };

  home.stateVersion = "26.05";
}
