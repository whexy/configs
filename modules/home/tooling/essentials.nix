args@{
  config,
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
        jq
        just
        magic-wormhole-rs
        mosh
        ripgrep
        rsync
        wget
        unzip
        zstd
        tailcat
      ]
      # The system's podman comes with its own configuration.
      ++ lib.optionals (!(args.osConfig.virtualisation.podman.enable or false)) [ podman ]
      # macOS ships the BSD userland, which lacks GNU tools like `timeout`.
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ coreutils ];
  };
}
