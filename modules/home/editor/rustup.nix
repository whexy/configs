# rustup comes without a toolchain, so cargo and rustc would fail on a new
# machine. rustup can install one on first use, but two commands that do so at
# once break each other, so it is installed ahead of time.
#
# On Linux rustup patches each toolchain it downloads to store paths: its
# glibc's loader and its own linker wrapper. Nothing in the store refers to a
# toolchain, so once rustup is upgraded, garbage collection takes those paths
# and the toolchain stops starting. Root them for as long as the toolchain is
# installed; paths already collected come back from the binary cache.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  rustup = lib.getExe' pkgs.rustup "rustup";
  keepRoots = "${pkgs.writeShellScript "rustup-toolchain-roots" (builtins.readFile ./rustup-roots.sh)} ${lib.escapeShellArg "${config.xdg.stateHome}/rustup-roots"}";
in
{
  config = lib.mkIf config.dotfiles.editor.rust.enable {
    home.activation = {
      rustupToolchainRoots = lib.mkIf isLinux (
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${keepRoots} \
            || warnEcho "Some Rust toolchains may stop working; see modules/home/editor/rustup.nix"
        ''
      );
      rustupDefaultToolchain = lib.mkIf isDarwin (
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          ${rustup} default >/dev/null 2>&1 || run ${rustup} default stable \
            || warnEcho "Rust is not installed yet; run: rustup default stable"
        ''
      );
    };

    # Not at activation, which may run before the network is up.
    systemd.user.services.rustup-default-toolchain = lib.mkIf isLinux {
      Unit.Description = "Install the stable Rust toolchain where none is chosen";
      Service = {
        # A oneshot would hold up the user's startup while it downloads.
        Type = "exec";
        ExecCondition = "${pkgs.writeShellScript "rustup-has-no-default" "! ${rustup} default >/dev/null 2>&1"}";
        ExecStart = "${pkgs.writeShellScript "rustup-default-stable" ''
          export PATH=${
            lib.makeBinPath [
              config.nix.package
              pkgs.coreutils
              pkgs.gnugrep
            ]
          }:$PATH
          ${rustup} default stable && ${keepRoots}
        ''}";
        Restart = "on-failure";
        RestartSec = 60;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
