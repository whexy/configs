# SketchyBar window-manager items (macOS).
#
# Renders one item per workspace plus a front-app item. AeroSpace's hooks
# (../../wm/aerospace.nix) signal changes through the `wm_state_change` event.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.panel;
  style = import ../sketchybar-style.nix { inherit config; };
  inherit (style) colors;

  sketchybar = lib.getExe pkgs.sketchybar;
  aerospace = lib.getExe pkgs.aerospace;
  sshWindow = lib.getExe config.programs.ssh-window.package;

  enabled = cfg.renderer == "sketchybar" && config.dotfiles.wm.darwin.enable;

  workspaces = lib.range 1 9;

  mkPlugin = name: pkgs.writeShellScript "sketchybar-wm-${name}";

  # Workspace items live inside the shared `spaces` capsule (bracket below):
  # only the active workspace gets an inset blue pill, the rest are bare text.
  # The plugin only toggles background.drawing, never background.color:
  # assigning background.color implicitly re-enables background.drawing in
  # sketchybar, which would turn every workspace's pill back on. The pill
  # color is constant and set once in the item declaration.
  workspacePlugin = mkPlugin "workspace" ''
    set_state() {
      ${sketchybar} --set "$NAME" icon.highlight="$1" icon.color="$2" \
        background.drawing="$3"
    }

    workspace="''${NAME#space.}"
    focused="''${FOCUSED_WORKSPACE:-$(${aerospace} list-workspaces --focused 2>/dev/null | /usr/bin/head -n 1)}"

    if [ "$workspace" = "$focused" ]; then
      set_state on ${colors.fg} on
    elif ${aerospace} list-windows --workspace "$workspace" --format '%{window-id}' 2>/dev/null | /usr/bin/grep -q .; then
      set_state off ${colors.fg} off
    else
      set_state off ${colors.fgDim} off
    fi
  '';

  frontAppPlugin = mkPlugin "front-app" ''
    if [ "$SENDER" = "front_app_switched" ] && [ -n "''${INFO:-}" ]; then
      app="$INFO"
    else
      app="$(${aerospace} list-windows --focused --format '%{app-name}' 2>/dev/null | /usr/bin/head -n 1)"
    fi

    ${sketchybar} --set "$NAME" label="''${app:-Desktop}"
  '';

  # Focus changes are not the only invalidation: starting or ending ssh can
  # change the focused window's binding in place, so this item also polls.
  sshContextPlugin = mkPlugin "ssh-context" ''
    if destination="$(${sshWindow} current 2>/dev/null)" && [ -n "$destination" ]; then
      ${sketchybar} --set "$NAME" drawing=on label="$destination"
    else
      ${sketchybar} --set "$NAME" drawing=off
    fi
  '';

  workspaceItem = n: {
    name = "space.${toString n}";
    side = "left";
    settings = {
      icon = n;
      "label.drawing" = "off";
      "icon.padding_left" = 8;
      "icon.padding_right" = 8;
      padding_left = 1;
      padding_right = 1;
      # The shared `spaces` bracket supplies the capsule; a workspace only
      # draws its own background while active, as a blue pill inset 3 pt.
      "background.drawing" = "off";
      "background.color" = colors.blue;
      "background.height" = style.capsule.height - 6;
      "background.corner_radius" = (style.capsule.height - 6) / 2;
      script = workspacePlugin;
    };
    clickScript = "${aerospace} workspace ${toString n}";
    subscribe = [ "wm_state_change" ];
  };

  frontAppItem = {
    name = "front_app";
    side = "left";
    settings = {
      icon = "󰣆";
      "icon.color" = colors.fgDim;
      "label.color" = colors.fgDim;
      "label.max_chars" = 40;
      script = frontAppPlugin;
    };
    subscribe = [
      "front_app_switched"
      "wm_state_change"
    ];
  };

  sshContextItem = {
    name = "ssh_context";
    side = "left";
    settings = {
      drawing = "off";
      updates = "on";
      update_freq = 5;
      script = sshContextPlugin;
      icon = "󰣀";
      "icon.color" = colors.green;
      "label.color" = colors.fg;
      "label.max_chars" = 40;
      "background.color" = colors.greenGlass;
      "background.border_color" = colors.greenBorder;
    };
    subscribe = [ "wm_state_change" ];
  };

  wmItems =
    (map workspaceItem workspaces)
    ++ [ frontAppItem ]
    ++ lib.optional config.programs.ssh-window.enable sshContextItem;

in
{
  config = lib.mkIf enabled {
    # Workspaces and the front app lead the bar's left side; other feature
    # modules (e.g. ai-quota) only add right-side items. The workspaces share
    # one capsule, drawn by the `spaces` bracket.
    dotfiles.panel.sketchybar = {
      items = lib.mkBefore wmItems;
      events = [ "wm_state_change" ];
      brackets = [
        {
          name = "spaces";
          members = map (n: "space.${toString n}") workspaces;
          settings = style.capsuleSettings;
        }
      ];
    };
  };
}
