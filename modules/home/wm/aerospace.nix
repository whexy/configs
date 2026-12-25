# Aerospace window manager configuration (macOS)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.wm;
  shared = import ./shared.nix { inherit config pkgs; };
  hyper = shared.hyper.aerospace;
  meh = shared.meh.aerospace;
  inherit (config.dotfiles.panel.sketchybar) reserve;
  sketchybar = lib.getExe pkgs.sketchybar;
in
{
  config = lib.mkIf cfg.darwin.enable {
    programs.aerospace = {
      enable = true;

      # Home Manager's launchd agent starts AeroSpace at login.
      launchd.enable = true;

      settings = {
        config-version = 2;
        exec-on-workspace-change = lib.optionals config.dotfiles.panel.sketchybar.enable [
          "/bin/bash"
          "-c"
          "${sketchybar} --trigger wm_state_change FOCUSED_WORKSPACE=$AEROSPACE_FOCUSED_WORKSPACE"
        ];
        on-focus-changed = [
          "move-mouse window-lazy-center"
        ]
        ++ lib.optional config.dotfiles.panel.sketchybar.enable "exec-and-forget ${sketchybar} --trigger wm_state_change";

        persistent-workspaces = map toString (lib.range 1 9);

        workspace-to-monitor-force-assignment = {
          "8" = [
            1
            "main"
          ];
          "9" = [
            3
            "main"
          ];
        };

        # A list holds per-monitor values, the trailing number the rest; the
        # pattern is a case-insensitive substring of the monitor name.
        gaps.outer.top =
          if reserve.builtInTop == reserve.top then
            reserve.top
          else
            [
              { monitor.built-in = reserve.builtInTop; }
              reserve.top
            ];

        mode.main.binding = {
          "${hyper}-s" = "layout tiles accordion";
          "${hyper}-h" = "focus left --boundaries all-monitors-outer-frame";
          "${hyper}-j" = "focus down --boundaries all-monitors-outer-frame";
          "${hyper}-k" = "focus up --boundaries all-monitors-outer-frame";
          "${hyper}-l" = "focus right --boundaries all-monitors-outer-frame";
          "${hyper}-tab" = "focus-back-and-forth";
          "${meh}-h" = "move left";
          "${meh}-j" = "move down";
          "${meh}-k" = "move up";
          "${meh}-l" = "move right";
          "${meh}-f" = "fullscreen";
          "${meh}-minus" = "resize smart -50";
          "${meh}-equal" = "resize smart +50";
          "${meh}-leftSquareBracket" = "join-with left";
          "${meh}-rightSquareBracket" = "join-with right";
          "${meh}-left" = "move-node-to-monitor --wrap-around prev";
          "${meh}-right" = "move-node-to-monitor --wrap-around next";
          "${hyper}-f" = "layout floating tiling";
          "${hyper}-left" = "focus-monitor --wrap-around prev";
          "${hyper}-right" = "focus-monitor --wrap-around next";
          "${hyper}-t" =
            {
              rex = "exec-and-forget open -b com.superlogical.rex";
              ssh-window = "exec-and-forget ${config.programs.ssh-window.package}/bin/ssh-window launch";
              ghostty = "exec-and-forget open -a Ghostty";
            }
            .${shared.terminal};
          "${hyper}-q" = "close";
        }
        # The 0 key stands for workspace 10.
        // lib.mergeAttrsList (
          map (
            n:
            let
              key = toString (lib.mod n 10);
            in
            {
              "${hyper}-${key}" = "workspace ${toString n}";
              "${meh}-${key}" = "move-node-to-workspace ${toString n} --focus-follows-window";
            }
          ) (lib.range 1 10)
        )
        // lib.optionalAttrs shared.t3codeDesktop {
          "${meh}-t" = "exec-and-forget open -a 'T3 Code (Nightly)'";
        }
        // {
          "${hyper}-semicolon" = "mode service";
        };

        mode.service.binding = {
          esc = [
            "reload-config"
            "mode main"
          ];
          r = [
            "flatten-workspace-tree"
            "mode main"
          ];
          backspace = [
            "close-all-windows-but-current"
            "mode main"
          ];
          "${meh}-h" = [
            "join-with left"
            "mode main"
          ];
          "${meh}-j" = [
            "join-with down"
            "mode main"
          ];
          "${meh}-k" = [
            "join-with up"
            "mode main"
          ];
          "${meh}-l" = [
            "join-with right"
            "mode main"
          ];
        };
      };
    };
  };
}
