# Neovim 0.13 added :connect over SSH after the 26.11 freeze.
# Remove this overlay once both Linux and Darwin evaluations warn.
_final: prev:
let
  neededVersion = "0.13.0";
  noOverride = prev.lib.versionAtLeast prev.neovim-unwrapped.version neededVersion;
in
{
  neovim-unwrapped = prev.lib.warnIf noOverride ''
    nixpkgs ships Neovim >= ${neededVersion} on ${prev.stdenv.hostPlatform.system}.
    Remove the neovim-connect overlay once both stable channels have caught up.
  '' (if noOverride then prev.neovim-unwrapped else prev.unstable.neovim-unwrapped);
}
