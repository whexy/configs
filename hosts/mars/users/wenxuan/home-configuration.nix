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
    # A100s, which have no video encoder.
    hardware.gpu = {
      vendor = "nvidia";
      videoEncoder = false;
    };
    tunnels.hostName = "mars";
  };

  home.homeDirectory = "/data/wenxuan";

  home.stateVersion = "26.05";
}
