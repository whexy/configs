# Nix group: user-level nix.conf and the nh CLI helper.
{
  config,
  flake,
  lib,
  perSystem,
  pkgs,
  inputs,
  osConfig ? null,
  ...
}:
let
  cfg = config.dotfiles.nix;
  ghToken = config.dotfiles.vcs.gh.token.enable;
  decrypt = flake.lib.agenixDecrypt {
    inherit pkgs;
    inherit (config.age) package;
    identity = config.age.key.path;
  };
  tokenFile = "${config.xdg.configHome}/nix/gh-token.conf";
  autoUpgrade = osConfig.dotfiles.autoUpgrade.enable or config.dotfiles.autoUpgrade.enable;
  cleanup = lib.getExe (
    pkgs.callPackage ../../../packages/nix-cleanup {
      nixPackage = lib.defaultTo pkgs.nix config.nix.package;
    }
  );
in
{
  imports = [
    inputs.nix-index-database.homeModules.default
    ./nh.nix
  ];

  options.dotfiles.nix = {
    caches.enable = lib.mkEnableOption "shared Nix client settings and binary caches (cache overrides require daemon trust)";
    ciCache.enable = lib.mkEnableOption ''
      substituting from whexy/ci-cache's cache of CI builds through this user's
      nix.conf. Integrated homes get it from the system daemon instead; a
      standalone home needs it only on the tailnet, where the cache is served,
      and only a user the daemon trusts can add a substituter
    '';
    pinRegistry.enable = lib.mkEnableOption "pinning the user nixpkgs registry and search path";
    gc.enable =
      lib.mkEnableOption "daily garbage collection keeping the current generation and one fallback per profile"
      // {
        default = autoUpgrade;
        defaultText = lib.literalExpression "osConfig.dotfiles.autoUpgrade.enable or config.dotfiles.autoUpgrade.enable";
      };

    ghTokenFlakes.enable = lib.mkEnableOption "using the GitHub token for private `github:` flake fetches";
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = autoUpgrade -> cfg.gc.enable;
          message = "Auto-updating homes must enable dotfiles.nix.gc.enable.";
        }
      ];
    }
    (lib.mkIf (cfg.caches.enable || cfg.ciCache.enable || cfg.ghTokenFlakes.enable) {
      # Home Manager uses this package to validate nix.conf, not to manage the daemon.
      nix.package = lib.mkDefault pkgs.nix;
    })
    (lib.mkIf cfg.caches.enable {
      nix.settings = import ../../../lib/nix-settings.nix;
    })
    (lib.mkIf cfg.ciCache.enable {
      nix.settings = import ../../../lib/ci-cache-settings.nix;
    })
    (lib.mkIf cfg.pinRegistry.enable {
      nix = {
        registry.nixpkgs.to = {
          type = "path";
          path = "${pkgs.callPackage ../../../lib/unfree-nixpkgs.nix { inherit (inputs) nixpkgs; }}";
        };
        # Deliberately unpinned: `nix shell unstable#pkg` reaches packages
        # newer than the stable branch.
        registry.unstable.to = {
          type = "github";
          owner = "NixOS";
          repo = "nixpkgs";
          ref = "nixpkgs-unstable";
        };
        nixPath = lib.mkBefore [ "nixpkgs=${inputs.nixpkgs}" ];
      };
    })
    # The system collector runs as root and never reaches profiles under this
    # user's XDG state directory, so integrated homes need this one too.
    (lib.mkIf cfg.gc.enable {
      nix.gc = {
        automatic = true;
        dates = "daily";
        randomizedDelaySec = "2h";
      };

      systemd.user.services.nix-gc.Service.ExecStart =
        lib.mkForce "${cleanup} --flake-lock ${../../../flake.lock}";
      launchd.agents.nix-gc.config.ProgramArguments = lib.mkForce [
        cleanup
        "--flake-lock"
        "${../../../flake.lock}"
      ];
    })
    (lib.mkIf cfg.ghTokenFlakes.enable {
      nix.extraOptions = ''
        !include ${tokenFile}
      '';

      home = {
        # Writes the fragment right after a `gh auth login`. With the agenix
        # token there is no login, and activation alone writes it.
        packages = lib.mkIf (!ghToken) [ perSystem.self.nix-gh-token ];

        # The token is known only on the machine, so the fragment stays out of
        # nix.settings and git. agenix's own service may decrypt after
        # activation, so the agenix token is read directly; without one, it is
        # the gh login's, and without a login nothing is written. If the token
        # is later rotated the fragment goes stale and every fetch it covers
        # fails with HTTP 401 until activation runs again, which validates the
        # token and drops or replaces the fragment. Bound to bare `github.com`,
        # that would be every public flake too.
        activation.nixGhToken = lib.hm.dag.entryAfter [ "linkGeneration" "agenixGenerateKey" ] ''
          ${lib.optionalString ghToken ''
            GH_TOKEN=$(${lib.getExe decrypt} ${../../../secrets/github-token.age} || true) \
          ''}run ${perSystem.self.nix-gh-token}/bin/nix-gh-token \
            --out ${lib.escapeShellArg tokenFile} \
            github.com/whexy \
            || warnEcho "The GitHub token for Nix was not refreshed"
        '';
      };
    })
  ];
}
