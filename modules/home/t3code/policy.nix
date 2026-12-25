# The managed policy the T3 Code server applies. No policy lives here: the
# server's wrapper runs `t3code-policy resolve` at each start, which fetches
# it from `flake.lib.t3.policy`, checks it with the server's own binary, and keeps the
# last good copy for when the URL is unreachable. A timer runs
# `t3code-policy update`, which restarts the server when the policy changes.
{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.t3code;
  inherit (pkgs.stdenv.hostPlatform) isDarwin;

  server =
    let
      control =
        (flake.lib.userService {
          inherit lib isDarwin;
          inherit (config.home) homeDirectory;
          inherit (config.systemd.user) systemctlPath;
        }).control
          (import ./units.nix).server;
    in
    {
      # Bounded, so the updater releases the lock the wrapper waits for. On
      # Linux the restart leaves a server stopped since the last check
      # stopped, and does not wait, as the new wrapper waits for the lock
      # this run holds.
      running = "timeout 5 ${control.running}";
      restart = "timeout 10 ${control.restart}";
    };

  # With the path unset, T3 would look for the machine's own policy; a path
  # set to a file that cannot exist means no policy at all.
  none = "${pkgs.emptyDirectory}/policy.json";

  command = pkgs.writeShellApplication {
    name = "t3code-policy";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.flock
      pkgs.gnugrep
      pkgs.jq
    ];
    text = ''
      t3=${lib.getExe' cfg.finalPackage "t3"}
      no_policy=${none}
      editor_url=${lib.escapeShellArg flake.lib.t3.policyEditor}
      policy_url=${lib.escapeShellArg flake.lib.t3.policy}
      alert_url=${lib.escapeShellArg flake.lib.t3.alertWebhook}
      # Nix's curl knows no CA bundle on macOS or non-NixOS Linux.
      export CURL_CA_BUNDLE=''${CURL_CA_BUNDLE:-${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt}
      server_running() { ${server.running}; }
      restart_server() { ${server.restart}; }
    ''
    + builtins.readFile ./policy.sh;
  };
in
{
  options.dotfiles.t3code.policy.resolver = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    internal = true;
    readOnly = true;
    default = {
      command = lib.getExe command;
      inherit none;
    };
    description = "The policy command the server's wrapper and updater run, and the path that means no policy.";
  };

  config = lib.mkIf (cfg.enable && cfg.server.enable) {
    home.packages = [ command ];
  };
}
