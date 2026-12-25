# Neovim 0.13 added :connect over SSH after the 26.11 freeze.
# Remove this overlay once both Linux and Darwin evaluations warn.
_final: prev:
let
  neededVersion = "0.13.0";
  noOverride = prev.lib.versionAtLeast prev.neovim-unwrapped.version neededVersion;
  source = prev.lib.warnIf noOverride ''
    nixpkgs ships Neovim >= ${neededVersion} on ${prev.stdenv.hostPlatform.system}.
    Remove the neovim-connect overlay once both stable channels have caught up.
  '' (if noOverride then prev else prev.unstable);
in
{
  # The wrapper names files inside neovim-unwrapped, so both must come from
  # the same channel.
  inherit (source) neovim-unwrapped wrapNeovimUnstable;
}
