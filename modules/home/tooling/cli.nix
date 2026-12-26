{
  config,
  pkgs,
  lib,
  inputs,
  perSystem,
  ...
}:
let
  # A stray Python `import` line in a shell script would start its screenshot
  # grab.
  imagemagick = pkgs.symlinkJoin {
    inherit (pkgs.imagemagick) name meta;
    paths = [ pkgs.imagemagick ];
    postBuild = ''
      rm "$out/bin/import"
    '';
  };
in
{
  config = lib.mkIf config.dotfiles.tooling.cli.enable {
    home.packages =
      with pkgs;
      [
        age
        inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.agenix
        bc
        bzip2
        cloudflared
        duf
        dust
        perSystem.self.doordash-cli
        fd
        # Video making installs the full ffmpeg, which then wins.
        (lib.lowPrio ffmpeg-headless)
        file
        gettext
        hyperfine
        imagemagick
        lazygit
        lldb
        lsof
        ncdu
        nix-output-monitor
        p7zip
        tldr
        unixtools.xxd
        unrar
        xz
      ]
      ++ lib.optionals config.targets.genericLinux.enable [
        _1password-cli
      ]
      # macOS ships caffeinate.
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
        ccusage
        pciutils
        perSystem.self.caffeinate
        psmisc
        tokei
        usbutils
        xvfb-run
        yt-dlp
      ]
      ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && config.dotfiles.hardware.gpu.vendor != null) [
        mesa-demos
        vulkan-tools
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
        container
      ];
  };
}
