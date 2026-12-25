{
  config,
  pkgs,
  lib,
  inputs,
  perSystem,
  ...
}:
{
  config = lib.mkIf config.dotfiles.tooling.cli.enable {
    home.packages =
      with pkgs;
      [
        age
        inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.agenix
        bzip2
        cloudflared
        duf
        dust
        perSystem.self.doordash-cli
        fd
        file
        lazygit
        lldb
        lsof
        ncdu
        nix-output-monitor
        p7zip
        tldr
        unrar
        xz
      ]
      ++ lib.optionals config.targets.genericLinux.enable [
        _1password-cli
      ]
      # macOS ships caffeinate.
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
        perSystem.self.caffeinate
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
        container
      ];
  };
}
