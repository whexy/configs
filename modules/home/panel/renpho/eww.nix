# Renpho weight widget for Eww (Linux).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.panel;

  icon = "󰓅";

  enabled = cfg.renpho.enable && cfg.renderer == "eww";

  weightScript = import ./weight.nix { inherit config lib pkgs; };
in
{
  config = lib.mkIf enabled {
    dotfiles.panel.eww = {
      # Eww drops the output of a command that fails, and the script fails to
      # mark its weight as stale.
      defs = ''
        (defpoll RENPHO :interval "300s"
          :initial ""
          "${weightScript} || true")

        (defwidget renpho []
          (box :class "pill renpho"
            (label :text {"${icon} " + (RENPHO == "" ? "…" : RENPHO + "kg")})))
      '';

      right = lib.mkAfter [ "renpho" ];

      styles = ''
        .renpho {
          color: #efb876;
        }
      '';
    };
  };
}
