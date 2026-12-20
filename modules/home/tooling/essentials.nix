{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.dotfiles.tooling.essentials.enable {
    home.packages =
      with pkgs;
      [
        witr
        curl
        inputs.home-manager.packages.${pkgs.stdenv.hostPlatform.system}.home-manager
        jq
        just
        magic-wormhole-rs
        mosh
        podman
        ripgrep
        rsync
        wget
        unzip
        zstd
        tailcat
      ]
      # macOS ships the BSD userland, which lacks GNU tools like `timeout`.
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ coreutils ];
  };
}
