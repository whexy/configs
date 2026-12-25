{ pkgs, perSystem, ... }:
{
  # Taken from the package so the instructions match the server's tools.
  packages = [
    (pkgs.runCommand "rea-skills" { } ''
      mkdir -p $out/share
      cp -R ${perSystem.llm-agents.rea}/lib/node_modules/rea-agents/skills $out/share/skills
    '')
  ];
}
