# Window-manager integration for the status bar.
#
# Contributes workspace and focused-window items to SketchyBar (macOS,
# AeroSpace or Paneru) and Eww (Linux, niri) through the extension points
# declared in ../default.nix, so the renderers stay WM-agnostic.
{
  imports = [
    ./sketchybar.nix
    ./eww.nix
  ];
}
