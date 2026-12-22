{ pkgs, perSystem, ... }:
{
  packages = [
    (pkgs.runCommand "rex-skill" { } ''
      # With no agents to detect, Rex writes just the shared skill and no hooks.
      mkdir -p "$TMPDIR/home" "$out/share/skills"
      HOME="$TMPDIR/home" PATH="" ${pkgs.lib.getExe perSystem.rex.rex} --autostart=false skill setup
      mv "$TMPDIR/home/.agents/skills/rex" "$out/share/skills/"
    '')
  ];
}
