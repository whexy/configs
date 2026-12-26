# What every agent launcher shares.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.agents.launcher;

  missingCommand = pkgs.writeShellApplication {
    name = "missing-command";
    runtimeInputs = [
      config.programs.nix-index.package
      pkgs.coreutils
      pkgs.gnused
    ];
    text = ''
      unset -f command_not_found_handle
      echo "$1: command not found" >&2
      packages=$(nix-locate --minimal --no-group --type x --type s --whole-name --at-root "/bin/$1" 2>/dev/null |
        sed -e '/^(/d' -e 's/\.[a-z]*$//' | sort -u | head -n 8 | paste -sd ' ') || true
      if [[ -n $packages ]]; then
        echo "It is in nixpkgs, in: $packages. Run it with: nix shell nixpkgs#<package> -c $1" >&2
      fi
      exit 127
    '';
  };
in
{
  options.dotfiles.agents.launcher = {
    gitConfig = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      # Agents commit as the user but did not write the code, so they leave
      # commits and tags unsigned while the user's own git keeps signing. The
      # include must come first: a later value wins. An agent has the gh login
      # but no SSH key, so GitHub's SSH URLs go over HTTPS.
      default = pkgs.writeText "agent-gitconfig" ''
        [include]
          path = ${config.xdg.configHome}/git/config
        [commit]
          gpgSign = false
        [tag]
          gpgSign = false
        [init]
          defaultBranch = main
        [url "https://github.com/"]
          insteadOf = git@github.com:
          insteadOf = ssh://git@github.com/
      '';
      defaultText = lib.literalMD "the user's git config with commit and tag signing off, GitHub over HTTPS, and `main` as the first branch";
      description = "Global git config of every agent session.";
    };

    missingCommandHint.enable = lib.mkEnableOption "naming the nixpkgs packages that have a command an agent's bash does not find";

    relayListeners = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Tailnet relay addresses the agents connect to directly, such as MCP
        servers'. Every launcher refuses to start its agent unless this user
        holds them (`dotfiles.tailnetRelay.checker`).
      '';
    };

    unsetEnv = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Variables of the process that starts an agent which the agent must not inherit.";
    };

    prelude = lib.mkOption {
      type = lib.types.lines;
      readOnly = true;
      # The agent and its tool shells inherit what these lines export, so a
      # secret must never go here; a tool that needs one loads it in its own
      # wrapper.
      default = ''
        export GIT_CONFIG_GLOBAL=${cfg.gitConfig}
      ''
      # An exported function reaches every bash below, `bash -c` included.
      + lib.optionalString cfg.missingCommandHint.enable ''
        command_not_found_handle() { ${lib.getExe missingCommand} "$1"; }
        export -f command_not_found_handle
      ''
      + lib.optionalString (cfg.unsetEnv != [ ]) ''
        unset ${lib.escapeShellArgs cfg.unsetEnv}
      ''
      + lib.optionalString (cfg.relayListeners != [ ]) ''
        ${config.dotfiles.tailnetRelay.checker} ${lib.escapeShellArgs cfg.relayListeners} || exit 1
      '';
      defaultText = lib.literalMD "an export of `gitConfig` as `GIT_CONFIG_GLOBAL`, the hint of `missingCommandHint`, the removal of `unsetEnv`, and the check of `relayListeners`";
      description = "Shell lines every agent launcher runs before starting its agent.";
    };
  };
}
