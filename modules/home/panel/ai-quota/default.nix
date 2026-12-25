# AI quota pills for the status bars and the tmux status line. Each renderer
# polls the public quota API itself; SketchyBar and tmux draw from a cached
# response.
#
# API and provider metadata and the quota semantics (summary.jq) come from
# the ai-quota-popup package, which renders the same data in detail.
{ config, lib, ... }:
{
  imports = [
    ./sketchybar.nix
    ./eww.nix
    ./tmux.nix
  ];

  config =
    lib.mkIf
      (
        config.dotfiles.wm.niri.enable
        && config.dotfiles.panel.renderer == "eww"
        && config.dotfiles.panel.aiQuota.enable
      )
      {
        programs.niri.settings.window-rules = lib.mkAfter [
          {
            matches = [ { app-id = "^ai-quota-popup$"; } ];
            open-floating = true;
            # Wayland toplevels cannot place themselves; sit above the
            # bottom-left pills instead of niri's centered default.
            default-floating-position = {
              x = 8;
              y = 8;
              relative-to = "bottom-left";
            };
          }
        ];
      };
}
