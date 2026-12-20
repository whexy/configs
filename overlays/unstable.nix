{ nixpkgs-unstable, nixpkgs-darwin-unstable }:
_final: prev:
let
  inherit (prev.stdenv.hostPlatform) isDarwin system;
  nixpkgs = if isDarwin then nixpkgs-darwin-unstable else nixpkgs-unstable;
in
{
  unstable = import nixpkgs {
    inherit system;
    inherit (prev) config;
  };
}
