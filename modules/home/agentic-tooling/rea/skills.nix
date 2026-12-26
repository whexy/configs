{ pkgs, perSystem, ... }:
{
  # Taken from the package so the instructions match the server's tools.
  packages = [
    (pkgs.runCommand "rea-skills" { } ''
      mkdir -p $out/share
      cp -R --no-preserve=mode ${perSystem.llm-agents.rea}/lib/node_modules/rea-agents/skills $out/share/skills
      skill=$out/share/skills/reverse-engineer-anything/SKILL.md
      [ "$(grep -cx '# REA' "$skill")" = 1 ]
      sed -i '/^# REA$/r ${./skill-local.md}' "$skill"
    '')
  ];
}
