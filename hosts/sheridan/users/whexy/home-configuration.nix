{ inputs, ... }:
{
  imports = [ inputs.self.homeModules.host-user ];

  dotfiles = {
    tooling.simpleStudio.enable = true;
    agenticTooling = {
      iphoneUse.enable = true;
      spark.enable = true;
    };
  };

  home.stateVersion = "26.05";
}
