# rustup patches each toolchain it downloads to store paths: its glibc's loader
# and its own linker wrapper. Nothing in the store refers to a toolchain, so
# once rustup is upgraded, garbage collection takes those paths and the
# toolchain stops starting. Root them for as long as the toolchain is installed;
# paths already collected come back from the binary cache.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf (config.dotfiles.editor.rust.enable && pkgs.stdenv.hostPlatform.isLinux) {
    home.activation.rustupToolchainRoots = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.writeShellScript "rustup-toolchain-roots" (builtins.readFile ./rustup-roots.sh)} \
        ${lib.escapeShellArg "${config.xdg.stateHome}/rustup-roots"} \
        || warnEcho "Some Rust toolchains may stop working; see modules/home/editor/rustup.nix"
    '';
  };
}
