{
  config,
  lib,
  flake,
  ...
}:
let
  cfg = config.dotfiles.agents.claude.managedSettings;
  policy = "/Library/Application Support/ClaudeCode/managed-settings.d/50-dotfiles.json";
in
{
  # A conflict with an unmanaged file aborts activation. Let the other
  # hooks finish first, including removal of obsolete shell access routes.
  system.activationScripts.postActivation.text = lib.mkAfter (
    if cfg.enable then
      ''
        mkdir -p '${builtins.dirOf policy}'
        if [ -e '${policy}' ] && [ ! -L '${policy}' ]; then
          echo 'Refusing to replace an unmanaged Claude policy: ${policy}' >&2
          exit 1
        fi
        ln -sfn ${builtins.toFile "claude-policy.json" (builtins.toJSON flake.lib.agentPolicy.claude)} '${policy}'
      ''
    else
      ''
        if [ -L '${policy}' ]; then
          case "$(readlink '${policy}')" in
            /nix/store/*) rm '${policy}' ;;
          esac
        fi
      ''
  );
}
