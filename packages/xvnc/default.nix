# TigerVNC's X server for screens that programs use without anyone watching.
{ pkgs, ... }:
pkgs.tigervnc.overrideAttrs (old: {
  pname = "xvnc";

  # With no viewer connected, Xvnc advances its frame clock once a second, and
  # every program that waits for a frame looks frozen.
  postPatch = old.postPatch + ''
    substituteInPlace common/rfb/VNCServerST.cxx \
      --replace-fail 'timeout = 1000;' 'timeout = 1000/rfb::Server::frameRate;'
  '';

  # -rendernode, which lets programs render on the GPU, needs DRI3.
  postBuild = builtins.replaceStrings [ "--disable-dri3" ] [ "--enable-dri3" ] old.postBuild;

  passthru = old.passthru // {
    updater = null; # follows nixpkgs' tigervnc
  };
})
