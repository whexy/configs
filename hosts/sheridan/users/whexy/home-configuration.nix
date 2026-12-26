{ inputs, ... }:
{
  imports = [ inputs.self.homeModules.host-user ];

  dotfiles = {
    tooling.simpleStudio.enable = true;
    agenticTooling.spark.enable = true;
  };

  home.stateVersion = "26.05";
}
