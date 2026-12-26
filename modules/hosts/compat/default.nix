# Compat group: run foreign binaries (envfs shebangs, nix-ld, binfmt emulation).
{ lib, pkgs, ... }:
{
  options.dotfiles.compat = {
    envfs.enable = lib.mkEnableOption "envfs (FUSE filesystem providing /usr/bin/env shebangs)";
    fallbackTools.enable = lib.mkEnableOption "bash and the basic GNU tools in /bin for processes whose PATH finds none; without envfs, /bin/bash alone";
    nix-ld = {
      enable = lib.mkEnableOption "nix-ld (run unpatched dynamic binaries)";
      browser = {
        enable = lib.mkEnableOption "the libraries that the Chromium of Playwright and Electron needs, in nix-ld";
        libraries = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          readOnly = true;
          description = "The libraries `browser.enable` adds.";
          default = with pkgs; [
            alsa-lib
            at-spi2-core
            cairo
            cups
            dbus
            expat
            fontconfig
            freetype
            gdk-pixbuf
            glib
            gtk3
            libdrm
            libgbm
            libglvnd
            libnotify
            libsecret
            libx11
            libxcb
            libxcomposite
            libxcursor
            libxdamage
            libxext
            libxfixes
            libxi
            libxkbcommon
            libxrandr
            libxrender
            libxscrnsaver
            libxshmfence
            libxtst
            nspr
            nss
            pango
          ];
          defaultText = lib.literalMD "GTK 3, NSS, X11 and the other libraries Chromium links";
        };
      };
    };
    binfmt.enable = lib.mkEnableOption "binfmt emulation of other Linux platforms";
  };
}
