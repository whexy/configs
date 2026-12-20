{ inputs, ... }:
{
  imports = [ inputs.self.homeModules.host-user ];

  dotfiles = {
    wm.darwin.windowManager = "aerospace";
    # Neovide is not in the binary cache, and its test suite hangs when this
    # headless Mac builds it.
    editor.neovide.enable = false;
    tooling.simpleStudio.enable = true;
    agenticTooling = {
      iphoneUse.enable = true;
      spark.enable = true;
    };
  };

  home.stateVersion = "26.05";
}
