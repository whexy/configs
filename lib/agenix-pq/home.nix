# #468's user identity for Home Manager: ~/.config/age/key.txt, made during
# activation, before agenix's service decrypts.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.age;

  generateKey = import ./generate-key.nix {
    inherit lib pkgs;
    inherit (cfg) package;
    inherit (cfg.key) path publicKeyPath;
    verbose = lib.elem cfg.verbosity [
      "progress"
      "detailed"
    ];
  };
in
{
  options.age = {
    key = {
      enable = lib.mkEnableOption "generating a post-quantum age user identity" // {
        default = true;
      };
      path = lib.mkOption {
        type = lib.types.path;
        default = "${config.xdg.configHome}/age/key.txt";
        defaultText = lib.literalExpression ''"''${config.xdg.configHome}/age/key.txt"'';
        description = "The user's post-quantum age identity (0600), generated while missing.";
      };
      publicKeyPath = lib.mkOption {
        type = lib.types.path;
        default = "${lib.removeSuffix ".txt" (toString cfg.key.path)}.pub";
        defaultText = lib.literalExpression ''"''${config.xdg.configHome}/age/key.pub"'';
        description = "The identity's recipient (0644), the line `secrets/secrets.nix` lists.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home.activation = {
      agenixGenerateKey = lib.mkIf cfg.key.enable (
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${pkgs.writeShellScript "agenix-home-generate-key" generateKey}
        ''
      );
    };
  };
}
