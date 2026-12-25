# `agenix-decrypt [age flags] <file.age>`: age --decrypt with the home's
# agenix identity. For activation steps that need a secret before agenix's
# own service, a systemd user service or launchd agent that may run after
# activation, has decrypted it. Run them after `agenixGenerateKey`, which
# makes the identity on a fresh home.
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
