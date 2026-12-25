# The hosts a Mac's Rex app declares: every flake home's
# dotfiles.terminal.rex.route but the Mac's own, labelled with the home's
# host name. Rex leaves out a declared host whose label a stored one already
# uses, so hosts added in the app keep their place.
{
  lib,
  flake,
  # Host name of the Mac, whose own home is never evaluated.
  self,
}:
let
  icon =
    os:
    if os == null then
      "server.rack"
    else if os.nixpkgs.hostPlatform.isDarwin then
      if os.dotfiles.hardware.display.macbookScreen then "macbook" else "macmini"
    else if os.dotfiles.desktop.enable then
      "desktopcomputer"
    else
      "server.rack";
in
map
  (
    {
      host,
      home,
      os,
      ...
    }:
    {
      label = host;
      # Derived from the label, so it stays the same across activations.
      id = "host:${flake.lib.uuidFrom "rex-host:${host}"}";
      endpoints = [ home.dotfiles.terminal.rex.route ];
      icon = icon os;
    }
  )
  (
    lib.filter ({ home, ... }: home.dotfiles.terminal.rex.route != null) (
      lib.concatLists (lib.attrValues (removeAttrs flake.lib.homes [ self ]))
    )
  )
