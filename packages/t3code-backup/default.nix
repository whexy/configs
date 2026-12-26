{ pkgs, ... }:
pkgs.writeShellApplication {
  name = "t3code-backup";
  # Python 3.14 is the first with zstd in its standard library.
  runtimeInputs = [ pkgs.python314 ];
  text = ''
    exec python3 -I ${./backup.py} "$@"
  '';
  derivationArgs.postCheck = ''
    ${pkgs.python314}/bin/python3 ${./.}/test_backup.py
  '';
}
