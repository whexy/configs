# gh, signed in with one GitHub token from agenix instead of a `gh auth login`
# on every machine.
#
# gh's wrapper reads the token on each run and exports it to that gh process
# alone, so no shell or agent environment holds it. git gets it through gh's
# credential helper. A token the caller brings wins.
{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.vcs.gh;

  loadToken = flake.lib.secretEnv.export {
    name = "gh";
    variable = "GH_TOKEN";
    path = config.age.secrets.github-token.path;
    required = false;
    callerHas = ''[ -n "''${GH_TOKEN:-}''${GITHUB_TOKEN:-}" ]'';
  };
in
{
  options.dotfiles.vcs.gh = {
    token.enable = lib.mkEnableOption "my GitHub token for gh, git over HTTPS and Nix, read from agenix";
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "The gh that git and the user run, with the token when it is enabled.";
      default =
        if cfg.token.enable then
          pkgs.symlinkJoin {
            inherit (pkgs.gh) name meta;
            paths = [ pkgs.gh ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram $out/bin/gh --run ${lib.escapeShellArg loadToken}
            '';
          }
        else
          pkgs.gh;
      defaultText = lib.literalMD "`pkgs.gh`, wrapped to load the token";
    };
  };

  config = lib.mkIf cfg.token.enable {
    age.secrets.github-token.file = ../../../secrets/github-token.age;
  };
}
