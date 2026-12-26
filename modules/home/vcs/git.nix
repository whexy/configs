{
  config,
  lib,
  flake,
  ...
}:
let
  cfg = config.dotfiles.vcs;
  signingKey = flake.lib.sshKeys.rsa;
  identity = {
    name = "Wenxuan Shi";
    email = "whexy@outlook.com";
  };
in
{
  config = lib.mkIf cfg.git.enable {
    home = {
      packages = [ cfg.gh.package ];

      # Disable system-level git config to prevent osxkeychain credential helper
      # on macOS from being automatically configured
      sessionVariables = {
        GIT_CONFIG_NOSYSTEM = "1";
      };
    };

    programs = {
      git = {
        enable = true;
        lfs.enable = true;

        # Agent scratch directories are per-machine and never belong to a repo.
        ignores = [
          ".claude/"
        ];

        signing = {
          key = signingKey;
          signByDefault = true;
          # The Ed25519 key verifies only commits dated before the RSA key took
          # over: Ed25519 signatures are easy to forge from 2027-04-03.
          allowedSigners = ''
            ${identity.email} ${signingKey}
            ${identity.email} valid-before="20261205" ${flake.lib.sshKeys.ed25519Signing}
          '';
        };

        settings = {
          user = identity;
          gpg.format = "ssh";

          credential = {
            "https://github.com" = {
              helper = "!${lib.getExe cfg.gh.package} auth git-credential";
            };
            "https://gist.github.com" = {
              helper = "!${lib.getExe cfg.gh.package} auth git-credential";
            };
          };
        };
      };

      delta = {
        enable = true;
        enableGitIntegration = true;
        options = {
          side-by-side = true;
        };
      };

      jujutsu = {
        enable = true;
        settings = {
          user = identity;
        };
      };
    };
  };
}
