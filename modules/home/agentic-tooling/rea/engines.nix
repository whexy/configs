# REA's optional engines.
#
# REA never installs or searches for these; each is selected by an absolute
# path in a `REA_*` variable. They are baked into a wrapper around the package,
# so the MCP server and the CLI on PATH see the same set.
{
  pkgs,
  lib,
  perSystem,
}:
let
  base = pkgs.llm-agents.rea;

  # pwntools on the exact profile REA was verified against.
  pwntoolsPython =
    let
      unicorn = perSystem.self.rea-unicorn;
      python = pkgs.python3.override {
        self = python;
        packageOverrides = pyself: super: {
          pyelftools = perSystem.self.rea-pyelftools;
          # This release reads its version from git, absent from the tarball.
          unicorn = (super.unicorn.override { inherit unicorn; }).overridePythonAttrs (old: {
            build-system = old.build-system ++ [ pyself.versioningit ];
            postPatch = ''
              substituteInPlace pyproject.toml --replace-fail '[tool.versioningit]' \
                '[tool.versioningit]
              default-version = "${unicorn.version}"'
            '';
          });
        };
      };
    in
    python.withPackages (ps: [ ps.pwntools ]);

  # pwndbg's own environment: GDB, gdbinit.py and the venv REA points it at.
  pwndbgVenv = perSystem.pwndbg.pwndbg.meta.pwndbgVenv;
  # pwndbg turns debuginfod back on after REA disables it, and this GDB has a
  # built-in server list, so it downloads libraries by build-id and loads one
  # as the executable. REA then rejects the session as no longer core-only.
  # A blank URL list is the one setting that resolves nothing.
  pwndbgGdb = pkgs.writeShellScript "rea-pwndbg-gdb" ''
    export DEBUGINFOD_URLS=" "
    exec ${pwndbgVenv}/bin/gdb "$@"
  '';

  browser = lib.getExe pkgs.chromium;

  prlimit = lib.getExe' pkgs.util-linux "prlimit";

  environment = {
    GHIDRA_INSTALL_DIR = "${pkgs.ghidra}/lib/ghidra";
    JAVA_HOME = "${pkgs.openjdk25}";

    # REA's sandboxed tools fall back to /usr/bin/prlimit, which NixOS does
    # not have.
    REA_EVM_PRLIMIT_COMMAND = prlimit;
    REA_FIRMWARE_PRLIMIT_COMMAND = prlimit;
    REA_JAVASCRIPT_PRLIMIT_COMMAND = prlimit;
    REA_SIGROK_PRLIMIT_COMMAND = prlimit;
    REA_TSHARK_PRLIMIT_COMMAND = prlimit;

    REA_BROWSER_EXECUTABLE = browser;

    REA_ADB_PATH = lib.getExe' pkgs.android-tools "adb";
    REA_APKTOOL_COMMAND = lib.getExe pkgs.apktool;
    REA_JADX_MCP_JAR = "${perSystem.self.jadx-headless-mcp}";

    REA_PWNTOOLS_PYTHON = lib.getExe pwntoolsPython;
    REA_PWNDBG_GDB = "${pwndbgGdb}";
    REA_PWNDBG_GDBINIT = "${pwndbgVenv}/share/pwndbg/gdbinit.py";
    REA_PWNDBG_VENV_PATH = "${pwndbgVenv}";

    REA_BINWALK_COMMAND = lib.getExe pkgs.binwalk;
    # REA's adapter targets 26.6.x.
    REA_UNBLOB_COMMAND = lib.getExe pkgs.unblob;

    REA_WAKARU_COMMAND = lib.getExe perSystem.self.wakaru;
    REA_MITMDUMP_COMMAND = lib.getExe' pkgs.mitmproxy "mitmdump";
    REA_ILSPY_CMD_PATH = lib.getExe pkgs.ilspycmd;
  };
in
{
  # A caller's own settings still win.
  package = pkgs.symlinkJoin {
    inherit (base) name meta;
    paths = [ base ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for program in rea rea-agents; do
        wrapProgram $out/bin/$program \
          ${lib.concatStringsSep " " (
            lib.mapAttrsToList (name: value: "--set-default ${name} ${lib.escapeShellArg value}") environment
          )}
      done
    '';
  };

  # Browser scenarios take the executable as a tool argument, so the agent
  # has to be able to read the path from its own environment.
  sessionVariables.REA_BROWSER_EXECUTABLE = browser;
}
