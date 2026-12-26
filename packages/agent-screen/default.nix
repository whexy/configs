# A private X display for each agent session: the service that creates and
# removes them, and the MCP server through which an agent sees and uses its own.
# modules/home/agentic-tooling/screen runs the service.
{
  pkgs,
  flake,
  perSystem,
  ...
}:
let
  inherit (pkgs) lib python3;

  fileset = lib.fileset.unions [
    ./pyproject.toml
    ./src
  ];

  checks = flake.lib.pythonChecks {
    inherit pkgs fileset;
    dir = ./.;
  };

  # A profile per screen: agents work in parallel, and Chrome locks a profile.
  # The service deletes it with the screen.
  browser = pkgs.writeShellApplication {
    name = "agent-screen-browser";
    runtimeInputs = [ pkgs.google-chrome ];
    text = ''
      [[ ''${DISPLAY-} =~ ^:2([0-9][0-9])(\.0)?$ ]] || {
        echo "agent-screen-browser: not on an agent screen" >&2
        exit 1
      }
      exec google-chrome-stable \
        --user-data-dir="$HOME/.cache/agent-screens/$((10#''${BASH_REMATCH[1]}))/chrome" \
        --no-first-run --no-default-browser-check --password-store=basic \
        --ozone-platform=x11 --new-window "$@"
    '';
  };

  panel = pkgs.writeShellApplication {
    name = "panel";
    runtimeInputs = with pkgs; [
      feh
      tint2
      xdotool
      xrdb
    ];
    text = ''
      xrdb -nocpp -merge ${./look/Xresources}
      feh --no-fehbg --bg-tile ${background}
      exec tint2 -c ${./look/tint2rc}
    '';
  };

  # Dots on gray, so that an empty desktop does not look like a blank program.
  background =
    pkgs.runCommand "agent-screen-background.png" { nativeBuildInputs = [ pkgs.imagemagick ]; }
      ''
        magick -size 24x24 'xc:#2b2931' -fill '#4a4752' -draw 'circle 12,12 12,13' "png:$out"
      '';

  look = pkgs.runCommand "agent-screen-look" { } ''
    mkdir -p $out/theme/openbox-3
    ln -s ${lib.getExe panel} $out/panel
    ln -s ${./look/themerc} $out/theme/openbox-3/themerc
    cat >$out/menu.xml <<EOF
    <?xml version="1.0" encoding="UTF-8"?>
    <openbox_menu xmlns="http://openbox.org/3.4/menu">
      <menu id="root-menu" label="Menu" execute="agent-screen menu"/>
    </openbox_menu>
    EOF
    # One desktop, so the bar names every window. Chrome fills the screen, and
    # the menu opens above the bar's button.
    cp ${pkgs.openbox}/etc/xdg/openbox/rc.xml $out/openbox.xml
    substituteInPlace $out/openbox.xml \
      --replace-fail '<name>Clearlooks</name>' "<name>$out/theme</name>" \
      --replace-fail '<titleLayout>NLIMC</titleLayout>' '<titleLayout>LIMC</titleLayout>' \
      --replace-fail '<animateIconify>yes' '<animateIconify>no' \
      --replace-fail '<size>8</size>' '<size>11</size>' \
      --replace-fail '<size>9</size>' '<size>11</size>' \
      --replace-fail '<weight>bold</weight>' '<weight>normal</weight>' \
      --replace-fail '<number>4</number>' '<number>1</number>' \
      --replace-fail '<file>menu.xml</file>' "<file>$out/menu.xml</file>" \
      --replace-fail '</keyboard>' '<keybind key="W-a"><action name="ShowMenu"><menu>root-menu</menu><position><x>0</x><y>-28</y></position></action></keybind></keyboard>' \
      --replace-fail '</applications>' '<application class="Google-chrome*" type="normal"><maximized>yes</maximized></application></applications>'
  '';

  domain = lib.removePrefix "host" (flake.lib.tailnetHost "host");

  setHost = ''
    export AGENT_SCREEN_HOST="''${AGENT_SCREEN_HOST:-$(uname -n)${domain}}"
  '';

  service = pkgs.writeShellApplication {
    name = "agent-screen";
    runtimeInputs = [
      browser
      perSystem.self.xvnc
      pkgs.coreutils
      pkgs.openbox
      pkgs.systemd
      pkgs.tailscale
      pkgs.xterm
    ];
    text = setHost + ''
      # The menu runs this program.
      PATH="$(dirname "$0"):$PATH"
      export AGENT_SCREEN_LOOK=${look}
      export AGENT_SCREEN_PASSWORD_FILE="''${AGENT_SCREEN_PASSWORD_FILE:-''${XDG_RUNTIME_DIR:-/run/user/$UID}/agenix/agent-screen-password}"
      exec ${python3}/bin/python3 -I ${./src/agent_screen.py} "$@"
    '';
  };

  tools = pkgs.buildEnv {
    name = "agent-screen-tools";
    pathsToLink = [ "/bin" ];
    paths = [
      pkgs.imagemagick
      pkgs.xdotool
      pkgs.xprop
    ];
  };

  desktop = pkgs.writeShellApplication {
    name = "agent-screen-mcp";
    text = setHost + ''
      export AGENT_SCREEN_TOOLS=${tools}/bin
      export AGENT_SCREEN_BASH=${lib.getExe pkgs.bashInteractive}
      exec ${python3}/bin/python3 -I ${./src/desktop_mcp.py}
    '';
  };
in
pkgs.symlinkJoin {
  name = "agent-screen";
  paths = [
    service
    desktop
    browser
  ];
  postBuild = ''
    mkdir -p $out/share/agent-screen $out/share/doc/agent-screen
    ln -s ${./shell-hook.sh} $out/share/agent-screen/shell-hook.sh
    ln -s ${./LICENSE.t3os} $out/share/doc/agent-screen/LICENSE.t3os
  '';

  passthru.tests = { inherit (checks) typecheck; };

  meta = {
    description = "Private X displays for coding agents, with an MCP server to use them";
    mainProgram = "agent-screen";
    platforms = lib.platforms.linux;
  };
}
