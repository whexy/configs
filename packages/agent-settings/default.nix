{ pkgs, flake }:
let
  inherit (pkgs) lib python3;

  fileset = lib.fileset.unions [
    ./pyproject.toml
    ./src
  ];
  src = lib.fileset.toSource {
    root = ./.;
    inherit fileset;
  };

  dependencies = p: [
    p.textual
    p.tomlkit
  ];

  # The interpreter basedpyright resolves imports against.
  devPython = python3.withPackages dependencies;

  checks = flake.lib.pythonChecks {
    inherit pkgs fileset;
    dir = ./.;
    python = devPython;
  };
in
python3.pkgs.buildPythonApplication {
  pname = "agent-settings";
  version = "1.0.0";
  pyproject = true;
  inherit src;

  build-system = [ python3.pkgs.hatchling ];
  dependencies = dependencies python3.pkgs;

  # The usual wrapper exports its bare python3 at the front of PATH and
  # PYTHONNOUSERSITE, which the agent it execs and every shell of that agent
  # would inherit.
  dontWrapPythonPrograms = true;
  postFixup = ''
    buildPythonPath "$out ''${pythonPath[*]}"
    patchPythonScript "$out/bin/agent-settings"
  '';

  passthru = {
    inherit devPython;
    tests = { inherit (checks) typecheck; };
  };

  meta = {
    description = "Writable Claude Code and Codex model selection with Nix-maintained defaults";
    mainProgram = "agent-settings";
    platforms = lib.platforms.unix;
  };
}
