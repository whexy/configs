{ inputs, ... }:
{
  imports = [ inputs.self.homeModules.host-user ];

  # Only this host: Ghidra brings REA's closure to about 2 GiB.
  dotfiles.agenticTooling.rea.enable = true;

  home.stateVersion = "26.05";
}
