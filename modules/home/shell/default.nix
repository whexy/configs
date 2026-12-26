# Shell group: zsh, nushell, motd.
args@{
  config,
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
      devExtras = lib.mkEnableOption "zsh developer extras: prompt, plugins and the shared tools in tools.nix";
    };
    nushell = {
      enable = shellEnable "nushell";
      devExtras = lib.mkEnableOption "nushell developer extras: prompt, completions and the shared tools in tools.nix";
    };
    userBinPath.enable = lib.mkOption {
      type = lib.types.bool;
      default = osConfig.dotfiles.shell.userBinPath.enable or false;
      defaultText = lib.literalExpression "osConfig.dotfiles.shell.userBinPath.enable or false";
      description = "Whether to put the folders user installs land in, such as ~/.local/bin and ~/.cargo/bin, last on PATH.";
    };
  };

  # Reaches what starts without the system's shell environment, such as the
  # T3 Code server.
  config.home.sessionVariablesExtra = lib.mkIf config.dotfiles.shell.userBinPath.enable (
    import ../../../lib/user-bin-path.nix
  );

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
