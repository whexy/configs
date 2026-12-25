# `agenix-decrypt [age flags] <file.age>`: age --decrypt with the home's
# agenix identity. For activation steps that need a secret before agenix's
# own service has decrypted it.
{
  pkgs,
  # The home's config.age.key.path and config.age.package.
  identity,
  package,
}:
pkgs.writeShellApplication {
  name = "agenix-decrypt";
  text = ''
    exec ${pkgs.lib.getExe package} --decrypt -i ${pkgs.lib.escapeShellArg identity} "$@"
  '';
}
