{ pkgs }:
pkgs.writeShellApplication {
  name = "check-machine";
  # By absolute path: on PATH this python3 would stand in for the one the
  # check looks at.
  text = ''
    exec ${pkgs.python3}/bin/python3 -I ${./check_machine.py} "$@"
  '';
  derivationArgs.postCheck = ''
    ${pkgs.python3}/bin/python3 ${./.}/test_check_machine.py
  '';
  meta = {
    description = "Check whether a machine is ready for coding agents";
    platforms = pkgs.lib.platforms.linux;
  };
}
