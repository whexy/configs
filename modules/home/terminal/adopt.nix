# totmux: move an already-running job into tmux. Only on Linux, since reptyr is
# Linux/FreeBSD-only.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.terminal;
in
{
  config = lib.mkIf (cfg.adopt.enable && cfg.tmux.enable && pkgs.stdenv.hostPlatform.isLinux) {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "totmux";
        runtimeInputs = with pkgs; [
          coreutils
          gnugrep
          gnused
          gawk
          procps
        ];
        text = ''
          reptyr=${lib.getExe pkgs.reptyr}

        ''
        + builtins.readFile ./adopt.sh;
      })
    ];
  };
}
