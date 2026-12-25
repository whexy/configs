# Spark's skill, which drives the `spark` CLI Spark Desktop installs.
{
  config,
  lib,
  ...
}:
lib.mkIf config.dotfiles.agenticTooling.spark.enable {
  dotfiles.agents.skills = import ./skills.nix { };
}
