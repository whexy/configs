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
    autoUpgrade.enable = true;
    hardware.gpu.vendor = "nvidia";
    tunnels.hostName = "venus";
  };

  home.stateVersion = "26.05";
}
