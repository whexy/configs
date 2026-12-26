{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.dotfiles.compat;
  wsl = config.dotfiles.platform.wsl.enable;

  host = pkgs.stdenv.hostPlatform.system;
  universe = [
    "x86_64-linux"
    "aarch64-linux"
    "riscv64-linux"
  ];
  emulated = lib.remove host universe;
in
{
  config = lib.mkMerge [
    # Disable envfs for WSL, because Windows expects /bin/mount to exist.
    (lib.mkIf cfg.envfs.enable { services.envfs.enable = lib.mkIf (!wsl) true; })

    (lib.mkIf (cfg.fallbackTools.enable && config.services.envfs.enable) {
      services.envfs.extraFallbackPathCommands = ''
        for tool in ${
          lib.concatMapStringsSep " " (pkg: "${lib.getBin pkg}/bin/*") (
            with pkgs;
            [
              bash
              coreutils
              findutils
              gawk
              gnugrep
              gnused
              gnutar
              gzip
            ]
          )
        }; do
          [ -e "$out/''${tool##*/}" ] || ln -s "$tool" "$out/"
        done
      '';
    })

    # NixOS-WSL makes its own /bin/bash.
    (lib.mkIf (cfg.fallbackTools.enable && !config.services.envfs.enable && !wsl) {
      systemd.tmpfiles.rules = [ "L+ /bin/bash - - - - ${lib.getExe pkgs.bash}" ];
    })

    (lib.mkIf cfg.appimage.enable {
      programs.appimage = {
        enable = true;
        binfmt = true;
      };
    })

    (lib.mkIf cfg.fhsPaths.enable {
      systemd.tmpfiles.rules = [
        "L+ /usr/share/zoneinfo - - - - /etc/zoneinfo"
        "d /usr/local/bin 0755 root root -"
      ];
    })

    (lib.mkIf cfg.nix-ld.enable {
      programs.nix-ld.enable = true;
      # Foreign binaries bring an OpenSSL without the nixpkgs patch that finds
      # NixOS's bundle. The one in uv's Python looks only here and for hashed
      # names in /etc/ssl/certs, which NixOS does not make.
      environment.etc."ssl/cert.pem".source = config.security.pki.caBundle;
    })

    (lib.mkIf (cfg.nix-ld.enable && cfg.nix-ld.wheels.enable) {
      programs.nix-ld = { inherit (cfg.nix-ld.wheels) libraries; };
    })

    (lib.mkIf (cfg.nix-ld.enable && cfg.nix-ld.browser.enable) {
      programs.nix-ld = { inherit (cfg.nix-ld.browser) libraries; };
      # Playwright checks for the libraries with ldd, which does not know
      # nix-ld, and refuses to launch a browser that would start. Its newer
      # releases check only Firefox and WebKit.
      environment.sessionVariables.PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "1";
    })

    (lib.mkIf cfg.binfmt.enable { boot.binfmt.emulatedSystems = emulated; })
  ];
}
