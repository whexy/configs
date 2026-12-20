{ config, ... }:
{
  # System secrets use the machine's age identity. The default SSH host keys
  # are not recipients.
  age.identityPaths = [ config.age.key.path ];
}
