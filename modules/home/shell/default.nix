# Shell group: zsh, nushell, motd.
args@{
  inputs,
  lib,
  ...
}:
let
  osConfig = args.osConfig or null;
  # Integrated homes follow the system shell group, which installs the
  # shells. Standalone homes have zsh, the login shell, on.
  shellEnable =
    name:
    lib.mkOption {
      type = lib.types.bool;
      default = if osConfig != null then osConfig.dotfiles.shell.${name}.enable else name == "zsh";
      defaultText = lib.literalExpression "osConfig.dotfiles.shell.${name}.enable, or ${
        lib.boolToString (name == "zsh")
      } without osConfig";
      description = "Whether to enable ${name}.";
    };
in
{
  options.dotfiles.shell = {
    motd = {
      enable = lib.mkEnableOption "system status message of the day (motd)";
    };
    zsh = {
      enable = shellEnable "zsh";
      devExtras = lib.mkEnableOption "shell developer extras (p10k prompt, fzf, zoxide, bat, direnv-instant)";
    };
    nushell = {
      enable = shellEnable "nushell";
      devExtras = lib.mkEnableOption "nushell developer extras (carapace, zoxide, direnv-instant, atuin, starship)";
    };
  };

  imports = [
    inputs.direnv-instant.homeModules.direnv-instant
    ./atuin.nix
    ./motd.nix
    ./tools.nix
    ./zsh.nix
    ./zsh-extras.nix
    ./nushell.nix
    ./nushell-extras.nix
  ];
}
